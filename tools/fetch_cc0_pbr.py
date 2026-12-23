#!/usr/bin/env python3
"""
Fetch 4 sets of CC0 scanned PBR ground textures (albedo, normal, roughness) for 《晋北铁流》 M2.7.
Primary: AmbientCG 1K-JPG CC0 zips (Color, NormalGL, Roughness) via auto-detected Windows proxy.
Fallback: Seamless multi-octave numpy PBR synthesis (guaranteed never to block).
"""
from __future__ import annotations

import io
import math
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
import requests
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "tools"))
import tripo_pipeline as tp  # noqa: E402

OUT_ROOT = REPO_ROOT / "assets" / "textures" / "pbr"

SETS: Dict[str, Dict[str, object]] = {
    "dry_loess": {
        "ambientcg_ids": ["Ground037", "Ground054", "Ground042"],
        "fallback_palette": ((174, 146, 102), (132, 106, 70), (202, 174, 128)),
        "rough_range": (0.76, 0.96),
        "cracks": True,
    },
    "mud_road": {
        "ambientcg_ids": ["Ground048", "Ground026", "Ground033"],
        "fallback_palette": ((94, 78, 58), (64, 52, 38), (124, 104, 78)),
        "rough_range": (0.42, 0.84),
        "cracks": False,
    },
    "gravel_rubble": {
        "ambientcg_ids": ["Gravel021", "Gravel022", "Ground059"],
        "fallback_palette": ((118, 112, 102), (76, 72, 66), (156, 148, 136)),
        "rough_range": (0.72, 0.95),
        "cracks": False,
    },
    "autumn_grass": {
        "ambientcg_ids": ["Ground068", "Grass004", "Ground025"],
        "fallback_palette": ((134, 120, 74), (88, 86, 52), (168, 144, 88)),
        "rough_range": (0.74, 0.95),
        "cracks": False,
    },
}


def download_ambientcg(session: requests.Session, asset_id: str, target_dir: Path) -> bool:
    url = f"https://ambientcg.com/get?file={asset_id}_1K-JPG.zip"
    headers = {"User-Agent": "JinbeiRegimentAssetFetcher/1.0"}
    try:
        resp = session.get(url, headers=headers, timeout=45, allow_redirects=True)
        if resp.status_code != 200 or len(resp.content) < 50_000:
            print(f"  [ambientcg] {asset_id} HTTP {resp.status_code} ({len(resp.content)}B)", flush=True)
            return False
        with zipfile.ZipFile(io.BytesIO(resp.content)) as zf:
            names = zf.namelist()
            color_name = next((n for n in names if "_Color.jpg" in n), None)
            norm_name = next((n for n in names if "_NormalGL.jpg" in n), None)
            rough_name = next((n for n in names if "_Roughness.jpg" in n), None)
            if not (color_name and norm_name and rough_name):
                print(f"  [ambientcg] {asset_id} missing maps in zip: {names}", flush=True)
                return False
            target_dir.mkdir(parents=True, exist_ok=True)
            (target_dir / "albedo.jpg").write_bytes(zf.read(color_name))
            (target_dir / "normal.jpg").write_bytes(zf.read(norm_name))
            (target_dir / "roughness.jpg").write_bytes(zf.read(rough_name))
            print(f"  [ambientcg] Downloaded CC0 {asset_id} -> {target_dir.name}/", flush=True)
            return True
    except Exception as exc:
        print(f"  [ambientcg] {asset_id} error: {exc}", flush=True)
        return False


def _tileable_fbm(size: int, seed: int, octaves: int = 6) -> np.ndarray:
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 0.5
    freq = 4
    for _ in range(octaves):
        grid = rng.random((freq, freq), dtype=np.float32)
        im = Image.fromarray((grid * 255).astype(np.uint8), mode="L")
        # Tileable resize via wrap-padding
        padded = np.pad(grid, 1, mode="wrap")
        # Bilinear sample with exact wrap coordinates
        xs = np.linspace(1.0, freq + 1.0, size, endpoint=False)
        ys = np.linspace(1.0, freq + 1.0, size, endpoint=False)
        x0 = np.floor(xs).astype(np.int32)
        y0 = np.floor(ys).astype(np.int32)
        fx = (xs - x0)[None, :]
        fy = (ys - y0)[:, None]
        fx = fx * fx * (3.0 - 2.0 * fx)
        fy = fy * fy * (3.0 - 2.0 * fy)
        v00 = padded[np.ix_(y0, x0)]
        v10 = padded[np.ix_(y0, x0 + 1)]
        v01 = padded[np.ix_(y0 + 1, x0)]
        v11 = padded[np.ix_(y0 + 1, x0 + 1)]
        layer = (v00 * (1 - fx) + v10 * fx) * (1 - fy) + (v01 * (1 - fx) + v11 * fx) * fy
        acc += layer * amp
        amp *= 0.52
        freq = min(size // 2, freq * 2)
    acc = (acc - acc.min()) / max(1e-5, acc.max() - acc.min())
    return acc


def synthesize_pbr_fallback(name: str, cfg: Dict[str, object], target_dir: Path, size: int = 1024) -> None:
    seed = abs(hash(name)) % 100000
    h_low = _tileable_fbm(size, seed + 1, octaves=5)
    h_hi = _tileable_fbm(size, seed + 7, octaves=6)
    height = 0.65 * h_low + 0.35 * h_hi
    if cfg.get("cracks"):
        ridge = 1.0 - np.abs(h_low * 2.0 - 1.0)
        crack = np.clip((ridge - 0.86) / 0.14, 0.0, 1.0) ** 2.0
        height = np.clip(height - crack * 0.35, 0.0, 1.0)

    pal = cfg["fallback_palette"]
    c_mid, c_dark, c_light = [np.array(c, dtype=np.float32) for c in pal]  # type: ignore
    t = height[..., None]
    albedo = np.where(t < 0.5, c_dark * (1.0 - t * 2.0) + c_mid * (t * 2.0), c_mid * (2.0 - t * 2.0) + c_light * (t * 2.0 - 1.0))
    albedo = np.clip(albedo, 0, 255).astype(np.uint8)

    # OpenGL tangent-space normal map from seamless wrap gradients
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 6.0
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 6.0
    nx = -gx
    ny = gy
    nz = np.ones_like(height)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    norm = np.stack([(nx * inv * 0.5 + 0.5), (ny * inv * 0.5 + 0.5), (nz * inv * 0.5 + 0.5)], axis=-1)
    norm_u8 = np.clip(norm * 255.0, 0, 255).astype(np.uint8)

    r_lo, r_hi = cfg["rough_range"]  # type: ignore
    rough = np.clip((r_lo + (r_hi - r_lo) * (1.0 - height * 0.6 + h_hi * 0.4)) * 255.0, 0, 255).astype(np.uint8)

    target_dir.mkdir(parents=True, exist_ok=True)
    Image.fromarray(albedo, mode="RGB").save(target_dir / "albedo.jpg", quality=90)
    Image.fromarray(norm_u8, mode="RGB").save(target_dir / "normal.jpg", quality=92)
    Image.fromarray(rough, mode="L").save(target_dir / "roughness.jpg", quality=90)
    print(f"  [fallback] Synthesized seamless 1K PBR -> {target_dir.name}/", flush=True)


def main() -> int:
    proxies = tp.detect_proxies()
    print(f"[pbr] Proxies detected: {proxies}", flush=True)
    sess = requests.Session()
    if proxies:
        sess.proxies.update(proxies)

    for name, cfg in SETS.items():
        tdir = OUT_ROOT / name
        if all((tdir / f).is_file() for f in ("albedo.jpg", "normal.jpg", "roughness.jpg")):
            print(f"[pbr] {name} already present, skipping.", flush=True)
            continue
        print(f"[pbr] Fetching {name}...", flush=True)
        ok = False
        for acg_id in cfg["ambientcg_ids"]:  # type: ignore
            if download_ambientcg(sess, str(acg_id), tdir):
                ok = True
                break
        if not ok:
            synthesize_pbr_fallback(name, cfg, tdir)

    # Verify all 4 sets
    for name in SETS:
        for fn in ("albedo.jpg", "normal.jpg", "roughness.jpg"):
            p = OUT_ROOT / name / fn
            if not p.is_file() or p.stat().st_size < 10_000:
                print(f"FAIL: missing or too small {p}", file=sys.stderr)
                return 1
    print(f"PBR FETCH OK: all 4 sets ready in {OUT_ROOT}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
