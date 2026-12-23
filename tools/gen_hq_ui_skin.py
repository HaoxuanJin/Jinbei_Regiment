#!/usr/bin/env python3
"""
Generate pixel-accurate Headquarters: WWII brushed dark-steel & angled crimson metal PNG UI skin
assets into `assets/ui/hq_skin/` using numpy + Pillow (2x supersampled LANCZOS).
"""
from __future__ import annotations

from pathlib import Path
from typing import Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

REPO_ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = REPO_ROOT / "assets" / "ui" / "hq_skin"


def brushed_metal_rgb(
    w: int,
    h: int,
    top_rgb: Tuple[int, int, int],
    bot_rgb: Tuple[int, int, int],
    grain_strength: float = 8.0,
    seed: int = 101,
) -> np.ndarray:
    rng = np.random.default_rng(seed)
    y = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    x = np.linspace(-1.0, 1.0, w, dtype=np.float32)[None, :]
    t0 = np.array(top_rgb, dtype=np.float32)[None, None, :]
    t1 = np.array(bot_rgb, dtype=np.float32)[None, None, :]
    base = t0 * (1.0 - y[..., None]) + t1 * y[..., None]

    # Subtle horizontal brushed steel streaks + micro grain
    row_noise = rng.normal(0.0, grain_strength, size=(h, 1, 1)).astype(np.float32)
    fine = rng.normal(0.0, grain_strength * 0.45, size=(h, w, 1)).astype(np.float32)
    # Blur fine horizontally to create realistic brushed streak texture
    fine_u8 = np.clip(fine[:, :, 0] * 4.0 + 128.0, 0, 255).astype(np.uint8)
    fine_img = Image.fromarray(fine_u8, mode="L").resize((max(4, w // 6), h), Image.Resampling.BILINEAR).resize((w, h), Image.Resampling.BILINEAR)
    streaks = (np.asarray(fine_img, dtype=np.float32) - 128.0) / 4.0

    # Gentle dark vignette at horizontal edges
    vig = 1.0 - 0.14 * (x * x)
    rgb = (base + row_noise * 0.55 + streaks[..., None] * 0.9) * vig[..., None]
    return np.clip(rgb, 0, 255).astype(np.uint8)


def save_2x(img_2x: Image.Image, path: Path) -> None:
    w, h = img_2x.size
    out = img_2x.resize((w // 2, h // 2), Image.Resampling.LANCZOS)
    path.parent.mkdir(parents=True, exist_ok=True)
    out.save(path, "PNG")
    print(f"[hq_skin] wrote {path.name} ({out.size[0]}x{out.size[1]})", flush=True)


def make_panel_steel_9slice() -> None:
    w, h = 256, 256  # 2x -> 128x128
    rgb = brushed_metal_rgb(w, h, (34, 40, 48), (19, 22, 27), grain_strength=7.5, seed=11)
    rgba = np.dstack([rgb, np.full((h, w), 236, dtype=np.uint8)])
    im = Image.fromarray(rgba, mode="RGBA")
    d = ImageDraw.Draw(im)
    # Outer dark steel border (4px at 2x = 2px)
    d.rectangle([0, 0, w - 1, h - 1], outline=(10, 12, 15, 255), width=4)
    # Gunmetal frame
    d.rectangle([4, 4, w - 5, h - 5], outline=(86, 94, 104, 230), width=2)
    # Crisp 1px silver inner top/left bevel highlight (2px at 2x)
    d.line([(6, 6), (w - 7, 6)], fill=(175, 186, 198, 170), width=2)
    d.line([(6, 6), (6, h - 7)], fill=(140, 150, 162, 110), width=2)
    # Dark inner bottom/right shadow
    d.line([(6, h - 7), (w - 7, h - 7)], fill=(8, 10, 12, 200), width=2)
    # Subtle corner rivets
    for cx, cy in ((16, 16), (w - 17, 16), (16, h - 17), (w - 17, h - 17)):
        d.ellipse([cx - 4, cy - 4, cx + 4, cy + 4], fill=(22, 26, 30, 255), outline=(120, 130, 142, 180), width=1)
        d.ellipse([cx - 2, cy - 2, cx, cy], fill=(185, 195, 205, 190))
    save_2x(im, OUT_DIR / "panel_steel_9slice.png")


def make_card_unit(state: str) -> None:
    w, h = 328, 224  # 2x -> 164x112
    cut = 16
    poly = [(cut, 2), (w - 3, 2), (w - 3, h - cut - 1), (w - cut - 1, h - 3), (2, h - 3), (2, cut)]
    if state == "normal":
        rgb = brushed_metal_rgb(w, h, (34, 40, 47), (18, 21, 26), grain_strength=6.5, seed=21)
        alpha_val = 212
        border = (92, 100, 110, 225)
        hi = (176, 188, 202, 140)
        accent = None
    elif state == "hover":
        rgb = brushed_metal_rgb(w, h, (48, 56, 66), (26, 31, 38), grain_strength=7.0, seed=22)
        alpha_val = 232
        border = (182, 190, 198, 245)
        hi = (232, 238, 244, 195)
        accent = (210, 184, 118, 130)
    else:  # selected
        rgb = brushed_metal_rgb(w, h, (56, 52, 42), (26, 26, 28), grain_strength=7.5, seed=23)
        alpha_val = 242
        border = (226, 178, 76, 255)
        hi = (255, 230, 152, 225)
        accent = (235, 182, 68, 255)

    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(poly, fill=alpha_val)
    im = Image.fromarray(rgb, mode="RGB").convert("RGBA")
    im.putalpha(mask)

    d = ImageDraw.Draw(im)
    d.polygon(poly, outline=border, width=4)
    # Top silver/gold bevel highlight
    d.line([(cut + 2, 6), (w - 7, 6)], fill=hi, width=2)
    d.line([(6, cut + 2), (6, h - 7)], fill=(hi[0], hi[1], hi[2], int(hi[3] * 0.6)), width=2)
    if accent is not None:
        # Top active tactical bar
        d.rectangle([cut + 12, 6, w - 18, 12], fill=accent)
    save_2x(im, OUT_DIR / f"card_unit_{state}.png")


def make_btn_endturn(state: str) -> None:
    w, h = 440, 116  # 2x -> 220x58
    slant = 34
    poly = [(slant, 4), (w - 5, 4), (w - 5, h - 5), (4, h - 5)]
    if state == "normal":
        rgb = brushed_metal_rgb(w, h, (132, 36, 32), (76, 18, 16), grain_strength=9.0, seed=31)
        border = (196, 118, 102, 240)
        hi = (242, 186, 172, 185)
    elif state == "hover":
        rgb = brushed_metal_rgb(w, h, (166, 46, 38), (98, 24, 20), grain_strength=9.5, seed=32)
        border = (238, 178, 112, 255)
        hi = (255, 224, 188, 225)
    else:  # pressed
        rgb = brushed_metal_rgb(w, h, (82, 20, 18), (56, 14, 12), grain_strength=8.0, seed=33)
        border = (158, 92, 78, 235)
        hi = (140, 72, 64, 110)

    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(poly, fill=248)
    im = Image.fromarray(rgb, mode="RGB").convert("RGBA")
    im.putalpha(mask)

    d = ImageDraw.Draw(im)
    d.polygon(poly, outline=(24, 8, 8, 255), width=6)
    inner_poly = [(slant + 4, 8), (w - 9, 8), (w - 9, h - 9), (10, h - 9)]
    d.polygon(inner_poly, outline=border, width=3)
    # Crisp 1px top brushed metallic catchlight
    d.line([(slant + 6, 10), (w - 11, 10)], fill=hi, width=2)
    # Subtle diagonal brushed hazard accent on left slant
    d.line([(slant + 10, 12), (20, h - 12)], fill=(hi[0], hi[1], hi[2], 95), width=3)
    save_2x(im, OUT_DIR / f"btn_endturn_{state}.png")


def make_btn_circle(state: str) -> None:
    s = 224  # 2x -> 112x112
    cx, cy = s // 2, s // 2
    r_outer = 100
    r_mid = 88
    r_inner = 78

    if state == "normal":
        rgb = brushed_metal_rgb(s, s, (46, 52, 60), (20, 24, 29), grain_strength=7.0, seed=41)
        ring_col = (112, 120, 130, 235)
        hi_col = (192, 204, 216, 165)
        glow_col = None
    elif state == "hover":
        rgb = brushed_metal_rgb(s, s, (62, 70, 80), (28, 34, 42), grain_strength=7.5, seed=42)
        ring_col = (206, 214, 224, 250)
        hi_col = (242, 248, 255, 215)
        glow_col = (190, 205, 225, 95)
    else:  # active
        rgb = brushed_metal_rgb(s, s, (72, 62, 42), (32, 28, 22), grain_strength=8.0, seed=43)
        ring_col = (238, 186, 74, 255)
        hi_col = (255, 234, 164, 240)
        glow_col = (238, 182, 62, 150)

    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    if glow_col is not None:
        glow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        ImageDraw.Draw(glow).ellipse([cx - r_outer - 4, cy - r_outer - 4, cx + r_outer + 4, cy + r_outer + 4], outline=glow_col, width=10)
        glow = glow.filter(ImageFilter.GaussianBlur(radius=6))
        canvas.alpha_composite(glow)

    # Disc filled with brushed steel
    disc = Image.fromarray(rgb, mode="RGB").convert("RGBA")
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).ellipse([cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer], fill=242)
    disc.putalpha(mask)
    canvas.alpha_composite(disc)

    d = ImageDraw.Draw(canvas)
    # Outer dark rim
    d.ellipse([cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer], outline=(10, 12, 15, 255), width=4)
    # Outer bright metallic ring
    d.ellipse([cx - r_outer + 4, cy - r_outer + 4, cx + r_outer - 4, cy + r_outer - 4], outline=ring_col, width=4)
    # Recessed dark channel between the double rings
    d.ellipse([cx - r_mid, cy - r_mid, cx + r_mid, cy + r_mid], outline=(12, 15, 18, 230), width=6)
    # Inner metallic bevel ring
    d.ellipse([cx - r_inner, cy - r_inner, cx + r_inner, cy + r_inner], outline=(ring_col[0], ring_col[1], ring_col[2], 185), width=3)
    # Top specular crescent
    d.arc([cx - r_inner + 4, cy - r_inner + 4, cx + r_inner - 4, cy + r_inner - 4], start=205, end=335, fill=hi_col, width=3)
    save_2x(canvas, OUT_DIR / f"btn_circle_{state}.png")


def make_top_strip() -> None:
    w, h = 1024, 72  # 2x -> 512x36
    slant = 28
    poly = [(0, 0), (w - 1, 0), (w - slant - 1, h - 3), (slant, h - 3)]
    rgb = brushed_metal_rgb(w, h, (28, 33, 39), (16, 19, 23), grain_strength=5.5, seed=51)
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(poly, fill=215)
    im = Image.fromarray(rgb, mode="RGB").convert("RGBA")
    im.putalpha(mask)
    d = ImageDraw.Draw(im)
    d.polygon(poly, outline=(88, 96, 108, 210), width=3)
    d.line([(slant + 4, h - 6), (w - slant - 5, h - 6)], fill=(176, 186, 198, 130), width=2)
    save_2x(im, OUT_DIR / "top_strip.png")


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make_panel_steel_9slice()
    for st in ("normal", "hover", "selected"):
        make_card_unit(st)
    for st in ("normal", "hover", "pressed"):
        make_btn_endturn(st)
    for st in ("normal", "hover", "active"):
        make_btn_circle(st)
    make_top_strip()
    print(f"HQ SKIN OK: 11 PNG assets generated in {OUT_DIR}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
