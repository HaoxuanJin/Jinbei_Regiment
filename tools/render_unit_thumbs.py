#!/usr/bin/env python3
"""
Blender 4.2 Headless 3/4 Top-Down Transparent 3D Unit Thumbnail Renderer (M2.7).

Usage:
  "C:\Program Files\Blender Foundation\Blender 4.2\blender.exe" --background --python tools/render_unit_thumbs.py
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

REPO_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = REPO_ROOT / "assets" / "models" / "tripo" / "manifest.json"
OUT_DIR = REPO_ROOT / "assets" / "ui" / "unit_thumbs"

# Per-slug yaw override (deg) so every miniature faces heroically toward bottom-right / front-right 3/4 view
YAW_DEGS = {
    "eighth_route_infantry": -40.0,
    "dadao_assault": -25.0,
    "hmg_team": -32.0,
    "jp_infantry_squad": -140.0,
    "jp_supply_truck": 35.0,
    "jp_sidecar_moto": 35.0,
    "type92_infantry_gun": -35.0,
    "jp_brick_blockhouse": -30.0,
    "supply_ammo_crate": -30.0,
    "loess_village_house": -32.0,
    "improvised_landmine": -35.0,
    "entrench_sandbags": -35.0,
}


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def world_bounds(objs):
    mn = Vector((1e9, 1e9, 1e9))
    mx = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type == "MESH":
            for corner in o.bound_box:
                w = o.matrix_world @ Vector(corner)
                mn.x = min(mn.x, w.x)
                mn.y = min(mn.y, w.y)
                mn.z = min(mn.z, w.z)
                mx.x = max(mx.x, w.x)
                mx.y = max(mx.y, w.y)
                mx.z = max(mx.z, w.z)
    return mn, mx


def render_one(slug: str, glb_path: Path, out_png: Path):
    clear_scene()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = 0.25

    # Subtle bright ambient studio world (film_transparent hides background)
    world = bpy.data.worlds.new("ThumbWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.42, 0.45, 0.50, 1.0)
        bg.inputs["Strength"].default_value = 0.9

    bpy.ops.import_scene.gltf(filepath=str(glb_path))
    objs = list(bpy.data.objects)
    bpy.context.view_layer.update()

    mn, mx = world_bounds(objs)
    size = mx - mn
    max_dim = max(size.x, size.y, size.z, 1e-4)
    scale = 1.85 / max_dim

    root = bpy.data.objects.new("ThumbRoot", None)
    bpy.context.scene.collection.objects.link(root)
    for o in objs:
        if o.parent is None:
            o.parent = root
    root.scale = (scale, scale, scale)
    root.rotation_euler = (0.0, 0.0, math.radians(YAW_DEGS.get(slug, -30.0)))
    bpy.context.view_layer.update()

    mn2, mx2 = world_bounds(objs)
    center = (mn2 + mx2) * 0.5
    root.location = (-center.x, -center.y, -center.z)
    bpy.context.view_layer.update()

    # Warm golden key light
    bpy.ops.object.light_add(type="AREA", location=(3.2, -3.5, 3.6))
    key = bpy.context.active_object
    key.data.energy = 260.0
    key.data.color = (1.0, 0.91, 0.78)
    key.data.size = 2.6
    key.rotation_euler = (Vector((0, 0, 0)) - key.location).to_track_quat("-Z", "Y").to_euler()

    # Cool blue rim light for crisp silhouette separation
    bpy.ops.object.light_add(type="AREA", location=(-3.4, 2.8, 2.5))
    rim = bpy.context.active_object
    rim.data.energy = 190.0
    rim.data.color = (0.68, 0.84, 1.0)
    rim.data.size = 2.2
    rim.rotation_euler = (Vector((0, 0, 0)) - rim.location).to_track_quat("-Z", "Y").to_euler()

    # Soft front-bottom fill so undersides don't go pitch black
    bpy.ops.object.light_add(type="AREA", location=(-1.5, -3.2, 0.6))
    fill = bpy.context.active_object
    fill.data.energy = 65.0
    fill.data.color = (0.85, 0.88, 0.94)
    fill.data.size = 3.0
    fill.rotation_euler = (Vector((0, 0, 0)) - fill.location).to_track_quat("-Z", "Y").to_euler()

    # 3/4 top-down camera
    bpy.ops.object.camera_add(location=(0.0, -3.35, 1.55))
    cam = bpy.context.active_object
    cam.data.lens = 52.0
    cam.rotation_euler = (Vector((0, 0, -0.02)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    out_png.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out_png)
    bpy.ops.render.render(write_still=True)
    print(f"[thumb] Rendered {out_png.name} ({out_png.stat().st_size // 1024} KB)", flush=True)


def main():
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    assets = manifest.get("assets", {})
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    count = 0
    for slug, entry in assets.items():
        rel = entry.get("relative_glb_path") or f"{slug}/{slug}.glb"
        glb_path = MANIFEST_PATH.parent / rel
        if not glb_path.is_file():
            print(f"[thumb] WARNING missing {glb_path}", flush=True)
            continue
        out_png = OUT_DIR / f"thumb_{slug}.png"
        render_one(slug, glb_path, out_png)
        count += 1
    print(f"[thumb] DONE: rendered {count} transparent 256x256 PNG thumbnails -> {OUT_DIR}", flush=True)


if __name__ == "__main__":
    main()
