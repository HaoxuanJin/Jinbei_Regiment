#!/usr/bin/env python3
"""
Blender 4.2 Headless Mesh & Texture Refinement for 《晋北铁流》 (M2.5).

Usage:
  blender --background --python tools/blender_refine.py -- \
    --input raw.glb \
    --out refined.glb \
    --target-tris 12000 \
    --max-tex 1024 \
    --jpeg-quality 85
"""
import argparse
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--target-tris", type=int, default=12000)
    ap.add_argument("--max-tex", type=int, default=1024)
    ap.add_argument("--jpeg-quality", type=int, default=85)
    return ap.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mesh_stats(objs):
    verts = 0
    tris = 0
    for o in objs:
        if o.type == "MESH":
            verts += len(o.data.vertices)
            o.data.calc_loop_triangles()
            tris += len(o.data.loop_triangles)
    return verts, tris


def world_bounds(objs):
    mn = Vector((1e9, 1e9, 1e9))
    mx = Vector((-1e9, -1e9, -1e9))
    found = False
    for o in objs:
        if o.type == "MESH":
            found = True
            for corner in o.bound_box:
                w = o.matrix_world @ Vector(corner)
                mn.x = min(mn.x, w.x)
                mn.y = min(mn.y, w.y)
                mn.z = min(mn.z, w.z)
                mx.x = max(mx.x, w.x)
                mx.y = max(mx.y, w.y)
                mx.z = max(mx.z, w.z)
    if not found:
        return Vector((0, 0, 0)), Vector((0, 0, 0))
    return mn, mx


def refine_meshes(objs, target_tris: int):
    meshes = [o for o in objs if o.type == "MESH"]
    before_v, before_t = mesh_stats(meshes)
    ratio = min(1.0, float(target_tris) / max(1, before_t))

    for o in meshes:
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o

        # 1. Weld seam doubles & enforce outward normals
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0005)
        bpy.ops.mesh.normals_make_consistent(inside=False)
        bpy.ops.object.mode_set(mode="OBJECT")

        # 2. Smooth shading + Collapse Decimate to target tri budget
        bpy.ops.object.shade_smooth()
        if ratio < 0.98:
            dec = o.modifiers.new(name="GameDecimate", type="DECIMATE")
            dec.decimate_type = "COLLAPSE"
            dec.ratio = ratio
            dec.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=dec.name)

        # 3. Matte weathered WWII roughness floor (remove plastic sheen)
        for mat in o.data.materials:
            if mat and mat.use_nodes:
                for node in mat.node_tree.nodes:
                    if node.type == "BSDF_PRINCIPLED":
                        rough_in = node.inputs.get("Roughness")
                        if rough_in is not None:
                            if not rough_in.is_linked:
                                rough_in.default_value = max(rough_in.default_value, 0.74)
                            else:
                                link = rough_in.links[0]
                                from_sock = link.from_socket
                                mat.node_tree.links.remove(link)
                                mr = mat.node_tree.nodes.new("ShaderNodeMapRange")
                                mr.inputs["From Min"].default_value = 0.0
                                mr.inputs["From Max"].default_value = 1.0
                                mr.inputs["To Min"].default_value = 0.48
                                mr.inputs["To Max"].default_value = 0.95
                                mat.node_tree.links.new(from_sock, mr.inputs["Value"])
                                mat.node_tree.links.new(mr.outputs["Result"], rough_in)

    after_v, after_t = mesh_stats(meshes)
    print(f"[blender-refine] verts {before_v}->{after_v}, tris {before_t}->{after_t}", flush=True)


def downscale_textures(max_tex: int):
    if max_tex <= 0:
        return
    resized = 0
    for img in bpy.data.images:
        w, h = img.size[0], img.size[1]
        if w <= 0 or h <= 0:
            continue
        if w > max_tex or h > max_tex:
            scale = float(max_tex) / float(max(w, h))
            nw = max(64, int(round(w * scale)))
            nh = max(64, int(round(h * scale)))
            img.scale(nw, nh)
            img.pack()
            resized += 1
            print(f"[blender-tex] resized '{img.name}': {w}x{h} -> {nw}x{nh}", flush=True)
    if resized == 0:
        print(f"[blender-tex] all textures already <= {max_tex}px", flush=True)


def ground_and_center(objs):
    bpy.context.view_layer.update()
    mn, mx = world_bounds(objs)
    cx = (mn.x + mx.x) * 0.5
    cy = (mn.y + mx.y) * 0.5
    min_z = mn.z
    root = bpy.data.objects.new("RefinedRoot", None)
    bpy.context.scene.collection.objects.link(root)
    for o in objs:
        if o.parent is None:
            o.parent = root
    root.location = (-cx, -cy, -min_z)
    bpy.context.view_layer.update()
    return root


def main():
    args = parse_args()
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=args.input)
    objs = list(bpy.data.objects)
    refine_meshes(objs, args.target_tris)
    downscale_textures(args.max_tex)
    root = ground_and_center(objs)

    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for o in objs:
        o.select_set(True)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_draco_mesh_compression_enable=False,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=args.jpeg_quality,
        export_texcoords=True,
        export_normals=True,
    )
    mb = out_path.stat().st_size / (1024.0 * 1024.0)
    print(f"[blender-export] wrote {out_path} ({mb:.2f} MB)", flush=True)


if __name__ == "__main__":
    main()
