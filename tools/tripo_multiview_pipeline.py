#!/usr/bin/env python3
"""
Production Multiview-to-Model + Blender 4.2 Refinement Pipeline for 《晋北铁流》 (M2.5).

Flow per asset:
  1. Auto-slice 2x2 white-gap orthographic turnaround sheet -> front/left/back/right 1024px PNGs.
  2. Upload 4 views via `POST /v3/files` -> submit `POST /v3/generation/multiview-to-model`
     (`pbr: true`, `texture_quality: "detailed"`, `face_limit: 24000`) -> download raw GLB.
  3. De-quantize raw GLB (if needed) and invoke Blender 4.2 (`tools/blender_refine.py`) to
     weld doubles, fix normals, decimate to 10k-14k tris, apply weathered matte roughness floor,
     downscale textures to 1024px JPEG (target <= 6 MB), and export standard non-Draco GLB.
  4. Validate final GLB (header, chunks, no KHR_mesh_quantization), compute SHA-256, and
     atomically archive to `assets/models/tripo/<slug>/<slug>.glb` + update `manifest.json`.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import datetime as dt
import json
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import requests
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "tools"))
import tripo_pipeline as tp  # noqa: E402

DEFAULT_BLENDER_EXE = Path(r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe")
_manifest_lock = threading.Lock()


def _find_split(profile: List[float], lo_frac: float, hi_frac: float) -> int:
    n = len(profile)
    lo = int(n * lo_frac)
    hi = int(n * hi_frac)
    # Find the widest contiguous near-white band (>= 253.0) and return its midpoint;
    # fallback to peak brightness if no wide white band exists.
    best_span = (-1, -1)
    run_start = -1
    for i in range(lo, hi):
        if profile[i] >= 253.0:
            if run_start < 0:
                run_start = i
        else:
            if run_start >= 0:
                if (i - run_start) > (best_span[1] - best_span[0]):
                    best_span = (run_start, i)
                run_start = -1
    if run_start >= 0 and (hi - run_start) > (best_span[1] - best_span[0]):
        best_span = (run_start, hi)
    if best_span[0] >= 0 and (best_span[1] - best_span[0]) >= 4:
        return (best_span[0] + best_span[1]) // 2

    best_i = (lo + hi) // 2
    best_val = -1.0
    for i in range(lo, hi):
        if profile[i] > best_val:
            best_val = profile[i]
            best_i = i
    return best_i


def _tight_pad_square(im: Image.Image, target_size: int = 1024) -> Image.Image:
    gray = im.convert("L")
    w, h = gray.size
    px = gray.load()
    x0, y0, x1, y1 = w, h, 0, 0
    for y in range(h):
        for x in range(w):
            if px[x, y] < 245:
                if x < x0:
                    x0 = x
                if y < y0:
                    y0 = y
                if x > x1:
                    x1 = x
                if y > y1:
                    y1 = y
    if x1 <= x0 or y1 <= y0:
        return im.resize((target_size, target_size), Image.Resampling.LANCZOS)
    cropped = im.crop((x0, y0, x1 + 1, y1 + 1))
    cw, ch = cropped.size
    side = int(max(cw, ch) * 1.12)
    canvas = Image.new("RGB", (side, side), (255, 255, 255))
    canvas.paste(cropped, ((side - cw) // 2, (side - ch) // 2))
    return canvas.resize((target_size, target_size), Image.Resampling.LANCZOS)


def slice_2x2(sheet_path: Path, out_dir: Path) -> Dict[str, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    im = Image.open(sheet_path).convert("RGB")
    gray = im.convert("L")
    w, h = gray.size
    col_means = [sum(gray.getpixel((x, y)) for y in range(0, h, 4)) / (h / 4.0) for x in range(w)]
    row_means = [sum(gray.getpixel((x, y)) for x in range(0, w, 4)) / (w / 4.0) for y in range(h)]
    sx = _find_split(col_means, 0.22, 0.78)
    sy = _find_split(row_means, 0.30, 0.70)
    crops = {
        "front": (0, 0, sx, sy),
        "left": (sx, 0, w, sy),
        "back": (0, sy, sx, h),
        "right": (sx, sy, w, h),
    }
    paths: Dict[str, Path] = {}
    for name, box in crops.items():
        sub = _tight_pad_square(im.crop(box), 1024)
        p = out_dir / f"view_{name}.png"
        sub.save(p, "PNG")
        paths[name] = p
    return paths


def upload_file(session: requests.Session, base_url: str, api_key: str, path: Path) -> str:
    url = f"{base_url}/files"
    headers = {"Authorization": f"Bearer {api_key}"}
    for attempt in range(4):
        try:
            with path.open("rb") as f:
                resp = session.post(
                    url,
                    headers=headers,
                    files={"file": (path.name, f, "image/png")},
                    timeout=90,
                )
            body = resp.json()
            if resp.status_code in (429, 500, 502, 503, 504) and attempt < 3:
                time.sleep(2.0 * (2**attempt))
                continue
            if resp.status_code >= 400 or (body.get("code") not in (None, 0)):
                raise RuntimeError(f"Upload failed ({resp.status_code}): {body}")
            data = body.get("data", body)
            token = data.get("file_token") or data.get("image_token")
            if not token:
                raise RuntimeError(f"No file_token in upload response: {body}")
            return str(token)
        except requests.RequestException:
            if attempt < 3:
                time.sleep(2.0 * (2**attempt))
                continue
            raise
    raise RuntimeError(f"Exhausted upload retries for {path}")


def submit_single_image(
    session: requests.Session,
    base_url: str,
    api_key: str,
    token: str,
    model_version: str,
) -> str:
    url = f"{base_url}/generation/image-to-model"
    headers = {"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"}
    candidates: List[Dict[str, Any]] = [
        {
            "model": model_version,
            "file": {"type": "png", "file_token": token},
            "texture": True,
            "pbr": True,
            "texture_quality": "detailed",
            "face_limit": 24000,
        },
        {
            "model": model_version,
            "file": {"file_token": token},
            "texture": True,
            "pbr": True,
            "face_limit": 24000,
        },
        {
            "model": model_version,
            "file_token": token,
            "pbr": True,
        },
    ]
    last_err = ""
    for payload in candidates:
        for attempt in range(4):
            resp = session.post(url, headers=headers, json=payload, timeout=60)
            try:
                body = resp.json()
            except Exception:
                body = {"raw": resp.text[:300]}
            if resp.status_code in (429, 500, 502, 503, 504) and attempt < 3:
                time.sleep(3.0 * (2**attempt))
                continue
            if resp.status_code < 400 and (body.get("code") in (None, 0)):
                data = body.get("data", body)
                task_id = data.get("task_id")
                if task_id:
                    return str(task_id)
            last_err = f"({resp.status_code}): {body}"
            break
    raise RuntimeError(f"Single-image submit failed {last_err}")


def submit_multiview(
    session: requests.Session,
    base_url: str,
    api_key: str,
    tokens: Dict[str, str],
    model_version: str,
) -> str:
    url = f"{base_url}/generation/multiview-to-model"
    headers = {"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"}
    files_payload = [
        {"type": "front", "file_token": tokens["front"]},
        {"type": "left", "file_token": tokens["left"]},
        {"type": "back", "file_token": tokens["back"]},
        {"type": "right", "file_token": tokens["right"]},
    ]
    payload: Dict[str, Any] = {
        "model": model_version,
        "files": files_payload,
        "texture": True,
        "pbr": True,
        "texture_quality": "detailed",
        "face_limit": 24000,
    }
    for attempt in range(4):
        resp = session.post(url, headers=headers, json=payload, timeout=60)
        body = resp.json()
        if resp.status_code in (429, 500, 502, 503, 504) and attempt < 3:
            time.sleep(3.0 * (2**attempt))
            continue
        if resp.status_code >= 400 or (body.get("code") not in (None, 0)):
            # Fallback to minimal payload
            payload2 = {"model": model_version, "files": files_payload, "pbr": True}
            resp = session.post(url, headers=headers, json=payload2, timeout=60)
            body = resp.json()
            if resp.status_code >= 400 or (body.get("code") not in (None, 0)):
                raise RuntimeError(f"Multiview submit failed ({resp.status_code}): {body}")
        data = body.get("data", body)
        task_id = data.get("task_id")
        if not task_id:
            raise RuntimeError(f"No task_id in multiview response: {body}")
        return str(task_id)
    raise RuntimeError("Exhausted multiview submit retries")


def poll_task(session: requests.Session, base_url: str, api_key: str, task_id: str, slug: str) -> Dict[str, Any]:
    url = f"{base_url}/tasks/{task_id}"
    headers = {"Authorization": f"Bearer {api_key}"}
    t0 = time.time()
    while True:
        try:
            resp = session.get(url, headers=headers, timeout=30)
            body = resp.json()
        except Exception:
            time.sleep(5.0)
            continue
        if resp.status_code in (429, 500, 502, 503, 504):
            time.sleep(5.0)
            continue
        if resp.status_code >= 400 or (body.get("code") not in (None, 0)):
            raise RuntimeError(f"[{slug}] Poll failed ({resp.status_code}): {body}")
        data = body.get("data", body)
        status = str(data.get("status", "")).lower()
        if status == "success":
            return data
        if status in ("failed", "cancelled", "canceled", "banned", "expired", "error"):
            raise RuntimeError(f"[{slug}] Task {task_id} ended with status={status}")
        if time.time() - t0 > 600:
            raise TimeoutError(f"[{slug}] Task {task_id} timed out after 600s")
        time.sleep(4.0)


def run_blender_refine(
    blender_exe: Path,
    in_glb: Path,
    out_glb: Path,
    target_tris: int,
    max_tex: int = 1024,
    jpeg_quality: int = 85,
) -> None:
    script = REPO_ROOT / "tools" / "blender_refine.py"
    cmd = [
        str(blender_exe),
        "--background",
        "--python",
        str(script),
        "--",
        "--input",
        str(in_glb),
        "--out",
        str(out_glb),
        "--target-tris",
        str(target_tris),
        "--max-tex",
        str(max_tex),
        "--jpeg-quality",
        str(jpeg_quality),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    if proc.returncode != 0 or not out_glb.is_file():
        raise RuntimeError(f"Blender refine failed (rc={proc.returncode}):\n{proc.stdout[-800:]}\n{proc.stderr[-800:]}")


def find_sheet(sheets_dir: Optional[Path], slug: str) -> Optional[Path]:
    if sheets_dir is None or not sheets_dir.is_dir():
        return None
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        cand = sheets_dir / f"{slug}{ext}"
        if cand.is_file():
            return cand
    for p in sheets_dir.iterdir():
        if p.is_file() and p.stem.startswith(slug) and p.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp"}:
            return p
    return None


def process_one(
    spec: Dict[str, Any],
    archive_root: Path,
    blender_exe: Path,
    sheet_path: Optional[Path],
    raw_glb_override: Optional[Path],
    api_key: Optional[str],
    proxies: Optional[Dict[str, str]],
    max_tex: int,
    jpeg_quality: int,
    single_image: bool = False,
    raw_out_dir: Optional[Path] = None,
) -> Dict[str, Any]:
    slug = spec["slug"]
    target_tris = int(spec.get("face_limit", 12000))
    task_id: Optional[str] = None
    preview_bytes: Optional[bytes] = None

    with tempfile.TemporaryDirectory(prefix=f"tripo_mv_{slug}_") as tmp_str:
        tmp_dir = Path(tmp_str)
        if raw_glb_override is not None:
            print(f"[{slug}] Reusing pre-generated raw GLB: {raw_glb_override.name}", flush=True)
            raw_bytes = raw_glb_override.read_bytes()
        else:
            if sheet_path is None:
                raise RuntimeError(f"[{slug}] No concept image/sheet found and no --raw-glb override.")
            if not api_key:
                raise RuntimeError(f"[{slug}] TRIPO_API_KEY required for Tripo v3 generation.")
            sess = requests.Session()
            if proxies:
                sess.proxies.update(proxies)
            if single_image:
                padded = _tight_pad_square(Image.open(sheet_path).convert("RGB"), 1024)
                single_png = tmp_dir / f"{slug}_single.png"
                padded.save(single_png, "PNG")
                token = upload_file(sess, tp.GLOBAL_BASE_URL, api_key, single_png)
                print(f"[{slug}] Uploaded single image, submitting image-to-model...", flush=True)
                task_id = submit_single_image(sess, tp.GLOBAL_BASE_URL, api_key, token, spec["model"])
                print(f"[{slug}] Image-to-model task {task_id} queued, polling...", flush=True)
            else:
                views = slice_2x2(sheet_path, tmp_dir / "views")
                tokens: Dict[str, str] = {}
                for k, p in views.items():
                    tokens[k] = upload_file(sess, tp.GLOBAL_BASE_URL, api_key, p)
                print(f"[{slug}] Uploaded 4 views, submitting multiview-to-model...", flush=True)
                task_id = submit_multiview(sess, tp.GLOBAL_BASE_URL, api_key, tokens, spec["model"])
                print(f"[{slug}] Multiview task {task_id} queued, polling...", flush=True)
            result = poll_task(sess, tp.GLOBAL_BASE_URL, api_key, task_id, slug)
            model_url, prev_url = tp.extract_output_urls(result)
            raw_bytes = sess.get(model_url, timeout=180).content
            if prev_url:
                try:
                    preview_bytes = sess.get(prev_url, timeout=60).content
                except Exception:
                    preview_bytes = None

        deq_bytes = tp.dequantize_glb_bytes(raw_bytes)
        if raw_out_dir is not None:
            raw_out_dir.mkdir(parents=True, exist_ok=True)
            raw_path = raw_out_dir / f"{slug}_raw.glb"
            tp.atomic_write_bytes(raw_path, deq_bytes)
            if preview_bytes:
                tp.atomic_write_bytes(raw_out_dir / f"{slug}_preview.webp", preview_bytes)
            mb = len(deq_bytes) / (1024.0 * 1024.0)
            print(f"[{slug}] Staged raw GLB -> {raw_path} ({mb:.2f} MB, task={task_id})", flush=True)
            return {
                "slug": slug,
                "raw_glb": str(raw_path),
                "task_id": task_id,
                "byte_size": len(deq_bytes),
                "pipeline": "single_image_raw" if single_image else "multiview_raw",
            }
        in_glb = tmp_dir / "in_deq.glb"
        in_glb.write_bytes(deq_bytes)

        out_glb = tmp_dir / "refined.glb"
        print(f"[{slug}] Running Blender 4.2 refine (target_tris={target_tris}, max_tex={max_tex})...", flush=True)
        run_blender_refine(blender_exe, in_glb, out_glb, target_tris, max_tex=max_tex, jpeg_quality=jpeg_quality)

        final_bytes = tp.dequantize_glb_bytes(out_glb.read_bytes())
        gltf_info = tp.validate_glb_bytes(final_bytes)
        if "KHR_mesh_quantization" in gltf_info.get("extensions_required", []):
            raise RuntimeError(f"[{slug}] Output GLB still requires KHR_mesh_quantization")

        asset_dir = archive_root / slug
        glb_path = asset_dir / f"{slug}.glb"
        tp.atomic_write_bytes(glb_path, final_bytes)

        preview_rel = f"{slug}/preview.webp" if (asset_dir / "preview.webp").is_file() else None
        if preview_bytes:
            prev_path = asset_dir / "preview.webp"
            tp.atomic_write_bytes(prev_path, preview_bytes)
            preview_rel = f"{slug}/preview.webp"

        now_iso = dt.datetime.now(dt.timezone.utc).isoformat()
        glb_hash = tp.sha256_bytes(final_bytes)
        record: Dict[str, Any] = {
            "slug": slug,
            "display_name": spec["display_name"],
            "category": spec["category"],
            "replaces": spec["replaces"],
            "target_height_m": spec["target_height_m"],
            "facing_yaw_deg": spec["facing_yaw_deg"],
            "glb_res_path": tp.to_godot_res_path(glb_path),
            "relative_glb_path": f"{slug}/{slug}.glb",
            "preview_file": preview_rel,
            "sha256": glb_hash,
            "byte_size": len(final_bytes),
            "face_limit": target_tris,
            "gltf_info": gltf_info,
            "pipeline": "multiview_blender",
            "task_id": task_id,
            "model": spec["model"],
            "prompt": spec["prompt"],
            "archived_at": now_iso,
        }
        tp.atomic_write_json(asset_dir / "metadata.json", record)
        with _manifest_lock:
            manifest = tp.load_manifest(archive_root)
            manifest["updated_at"] = now_iso
            manifest["generator"] = "Tripo 3D v3 Multiview + Blender 4.2 (tools/tripo_multiview_pipeline.py)"
            manifest["assets"][slug] = record
            tp.atomic_write_json(archive_root / "manifest.json", manifest)

        mb = len(final_bytes) / (1024.0 * 1024.0)
        print(f"[{slug}] Refined & archived OK ({mb:.2f} MB, sha256={glb_hash[:12]})", flush=True)
        return record


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Tripo v3 Multiview + Blender 4.2 Refinement Pipeline (M2.5)")
    ap.add_argument("--catalog", type=Path, default=tp.default_catalog_path())
    ap.add_argument("--archive-root", type=Path, default=tp.default_archive_root())
    ap.add_argument("--sheets-dir", type=Path, default=None, help="Directory containing <slug>.png concept images or 2x2 turnaround sheets")
    ap.add_argument("--single-image", action="store_true", help="Use Tripo v3 image-to-model for all selected assets (or specify slugs via --single-image-slugs)")
    ap.add_argument("--single-image-slugs", type=str, default="", help="Comma-separated slugs to run via image-to-model instead of 2x2 multiview")
    ap.add_argument("--raw-out-dir", type=Path, default=None, help="Stage raw de-quantized GLBs into this directory without running Blender refine or overwriting archive")
    ap.add_argument("--raw-glb", action="append", default=[], help="Override raw GLB as slug=path (skips Tripo)")
    ap.add_argument("--blender", type=Path, default=DEFAULT_BLENDER_EXE)
    ap.add_argument("--parallel", type=int, default=3)
    ap.add_argument("--only", type=str, default="")
    ap.add_argument("--skip-existing-multiview", action="store_true")
    ap.add_argument("--max-tex", type=int, default=1024)
    ap.add_argument("--jpeg-quality", type=int, default=85)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    _, specs = tp.load_catalog(args.catalog)
    if args.only.strip():
        wanted = {s.strip() for s in args.only.split(",") if s.strip()}
        specs = [s for s in specs if s["slug"] in wanted]

    raw_overrides: Dict[str, Path] = {}
    for item in args.raw_glb:
        if "=" not in item:
            raise SystemExit(f"Invalid --raw-glb '{item}', expected slug=path")
        k, v = item.split("=", 1)
        raw_overrides[k.strip()] = Path(v.strip())

    manifest = tp.load_manifest(args.archive_root)
    to_run: List[Tuple[Dict[str, Any], Optional[Path], Optional[Path]]] = []
    for s in specs:
        slug = s["slug"]
        existing = manifest.get("assets", {}).get(slug, {})
        if args.skip_existing_multiview and existing.get("pipeline") == "multiview_blender":
            print(f"[{slug}] Already multiview_blender archived, skipping.")
            continue
        raw_ov = raw_overrides.get(slug)
        sheet = None if raw_ov else find_sheet(args.sheets_dir, slug)
        if args.dry_run:
            src = f"raw={raw_ov}" if raw_ov else (f"sheet={sheet}" if sheet else "MISSING")
            print(f"  [PLAN] {slug} -> {src} (tris={s['face_limit']})")
        else:
            to_run.append((s, sheet, raw_ov))

    if args.dry_run:
        print(f"DRY RUN OK: {len(specs)} specs inspected.")
        return 0

    if args.raw_out_dir is None and not args.blender.is_file():
        print(f"Blender executable not found: {args.blender}", file=sys.stderr)
        return 2

    single_slugs = {s.strip() for s in args.single_image_slugs.split(",") if s.strip()}
    needs_api = any(raw_ov is None for _, _, raw_ov in to_run)
    api_key = tp.resolve_api_key() if needs_api else None
    proxies = tp.detect_proxies() if needs_api else None

    failures: List[Tuple[str, str]] = []
    workers = max(1, min(args.parallel, len(to_run))) if to_run else 1
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futs = {
            pool.submit(
                process_one,
                spec,
                args.archive_root,
                args.blender,
                sheet,
                raw_ov,
                api_key,
                proxies,
                args.max_tex,
                args.jpeg_quality,
                args.single_image or (spec["slug"] in single_slugs),
                args.raw_out_dir,
            ): spec["slug"]
            for spec, sheet, raw_ov in to_run
        }
        for fut in concurrent.futures.as_completed(futs):
            slug = futs[fut]
            try:
                fut.result()
            except Exception as exc:
                print(f"[{slug}] FAILED: {exc}", file=sys.stderr, flush=True)
                failures.append((slug, str(exc)))

    if args.raw_out_dir is not None:
        if failures:
            for slug, err in failures:
                print(f"FAIL [{slug}]: {err}", file=sys.stderr)
            return 1
        print(f"RAW STAGING DONE: {len(to_run)} raw GLBs staged -> {args.raw_out_dir}")
        return 0

    ok, issues = tp.verify_archive(args.archive_root)
    if failures or not ok:
        for slug, err in failures:
            print(f"FAIL [{slug}]: {err}", file=sys.stderr)
        for issue in issues:
            print(f"VERIFY FAIL: {issue}", file=sys.stderr)
        return 1
    print(f"MULTIVIEW PIPELINE DONE: {len(to_run)} assets refined & verified OK.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
