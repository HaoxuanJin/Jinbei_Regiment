class_name ModelLibrary
extends RefCounted
## M2 Tripo 3D 微缩资产库：读取 manifest.json、缓存 GLB、自动 AABB 归一化缩放 + XZ 居中 + 底面精准贴齐 Y=0 + 朝向校正。
## 任何资产缺失或加载失败时返回 null，由调用方无缝回退程序化图元。

const MANIFEST_PATH: String = "res://assets/models/tripo/manifest.json"

const PIECE_SLUGS: Dictionary = {
	"infantry": "eighth_route_infantry",
	"sword": "dadao_assault",
	"mg": "hmg_team",
	"jp_infantry": "jp_infantry_squad",
	"jp_motor_infantry": "jp_infantry_squad",
	"truck": "jp_supply_truck",
	"motorcycle": "jp_sidecar_moto",
	"gun": "type92_infantry_gun",
	"blockhouse": "jp_brick_blockhouse",
	"crate": "supply_ammo_crate",
	"village": "loess_village_house",
	"mine": "improvised_landmine",
}

## 视觉微调覆盖表（在目检 Tripo 资产后校正车辆正面与 HexUtil.DIRS[facing] 一致）
const YAW_OVERRIDES: Dictionary = {
	"jp_supply_truck": 90.0,
	"jp_sidecar_moto": 180.0,
}
const SCALE_OVERRIDES: Dictionary = {}

static var _loaded: bool = false
static var _entries: Dictionary = {}     # slug -> Dictionary
static var _scenes: Dictionary = {}      # slug -> PackedScene (or null)


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var dict: Dictionary = parsed
		var assets_v: Variant = dict.get("assets", dict.get("items", []))
		if assets_v is Array:
			for item: Variant in assets_v as Array:
				if item is Dictionary:
					var d: Dictionary = item
					var slug: String = str(d.get("slug", ""))
					if slug != "":
						_entries[slug] = d
		elif assets_v is Dictionary:
			for k: Variant in (assets_v as Dictionary).keys():
				var v: Variant = (assets_v as Dictionary)[k]
				if v is Dictionary:
					_entries[str(k)] = v
	elif parsed is Array:
		for item2: Variant in parsed as Array:
			if item2 is Dictionary:
				var d2: Dictionary = item2
				var slug2: String = str(d2.get("slug", ""))
				if slug2 != "":
					_entries[slug2] = d2


static func clear_cache() -> void:
	for v: Variant in _scenes.values():
		if v is Node and is_instance_valid(v):
			(v as Node).free()
	_scenes.clear()


static func reload() -> void:
	_loaded = false
	_entries.clear()
	clear_cache()
	ensure_loaded()


static func slug_for_piece(kind: String) -> String:
	return str(PIECE_SLUGS.get(kind, ""))


static func has_model(slug: String) -> bool:
	if slug == "":
		return false
	ensure_loaded()
	var path: String = _glb_path(slug)
	if path == "":
		return false
	return ResourceLoader.exists(path) or FileAccess.file_exists(ProjectSettings.globalize_path(path))


static func _glb_path(slug: String) -> String:
	var d: Dictionary = _entries.get(slug, {})
	var p: String = str(d.get("glb_res_path", ""))
	if p == "":
		p = "res://assets/models/tripo/%s/%s.glb" % [slug, slug]
	return p


static func _load_raw_node(slug: String) -> Node:
	var path: String = _glb_path(slug)
	if path == "":
		return null
	if _scenes.has(slug):
		var cached: Variant = _scenes[slug]
		if cached is PackedScene:
			return (cached as PackedScene).instantiate()
		if cached is Node:
			return (cached as Node).duplicate()
		return null
	# 1) 优先用 Godot 导入的 PackedScene（跳过残留 valid=false 的旧 .import）
	var can_res_load: bool = ResourceLoader.exists(path)
	if can_res_load and FileAccess.file_exists(path + ".import"):
		var imp_f: FileAccess = FileAccess.open(path + ".import", FileAccess.READ)
		if imp_f != null:
			if imp_f.get_as_text().contains("valid=false"):
				can_res_load = false
			imp_f.close()
	if can_res_load:
		var res: Resource = ResourceLoader.load(path)
		if res is PackedScene:
			_scenes[slug] = res
			return (res as PackedScene).instantiate()
	# 2) 若 .glb.import 尚未就绪或为旧缓存，使用内置 GLTFDocument 直接加载 .glb 并缓存原型节点
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var doc: GLTFDocument = GLTFDocument.new()
		var st: GLTFState = GLTFState.new()
		if doc.append_from_file(abs_path, st) == OK:
			var proto: Node = doc.generate_scene(st)
			if proto != null:
				_scenes[slug] = proto
				return proto.duplicate()
	_scenes[slug] = null
	return null


## 实例化归一化微缩模型：底面精准 Y=0，XZ 居中，高为 target_height_m，正面朝 -Z（Godot 惯例）。
static func instantiate(slug: String, override_height: float = -1.0, extra_yaw_deg: float = 0.0) -> Node3D:
	if not has_model(slug):
		return null
	var raw: Node = _load_raw_node(slug)
	if raw == null or not (raw is Node3D):
		if raw != null:
			raw.queue_free()
		return null
	var raw3d: Node3D = raw as Node3D
	var d: Dictionary = _entries.get(slug, {})
	var target_h: float = override_height if override_height > 0.0 else float(d.get("target_height_m", 0.6))
	var scale_mult: float = float(SCALE_OVERRIDES.get(slug, 1.0))
	var yaw_deg: float = float(d.get("facing_yaw_deg", 0.0)) + float(YAW_OVERRIDES.get(slug, 0.0)) + extra_yaw_deg
	var pivot: Node3D = Node3D.new()
	pivot.name = "Model_" + slug
	var rot_holder: Node3D = Node3D.new()
	rot_holder.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	rot_holder.add_child(raw3d)
	pivot.add_child(rot_holder)
	# 计算合并 AABB（相对 pivot）
	var box: Dictionary = {"valid": false, "min": Vector3(INF, INF, INF), "max": Vector3(-INF, -INF, -INF)}
	_accum_aabb(rot_holder, Transform3D.IDENTITY, box)
	if not bool(box["valid"]):
		pivot.queue_free()
		return null
	var bmin: Vector3 = box["min"]
	var bmax: Vector3 = box["max"]
	var size: Vector3 = bmax - bmin
	var h: float = maxf(size.y, 0.001)
	var s: float = (target_h / h) * scale_mult
	# 防止特别宽扁的模型超出六角格底座（限制水平最大径）
	var max_horiz: float = maxf(size.x, size.z) * s
	var cap_w: float = 1.55 if slug in ["jp_brick_blockhouse", "loess_village_house"] else 0.92
	if max_horiz > cap_w:
		s *= cap_w / max_horiz
	var cx: float = (bmin.x + bmax.x) * 0.5
	var cz: float = (bmin.z + bmax.z) * 0.5
	rot_holder.scale = Vector3.ONE * s
	rot_holder.position = Vector3(-cx * s, -bmin.y * s, -cz * s)
	_polish_meshes(raw3d)
	return pivot


static func _accum_aabb(node: Node, parent_xf: Transform3D, box: Dictionary) -> void:
	var xf: Transform3D = parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var aabb: AABB = mi.mesh.get_aabb()
			for ix: int in 2:
				for iy: int in 2:
					for iz: int in 2:
						var corner: Vector3 = Vector3(
							aabb.position.x + (aabb.size.x if ix == 1 else 0.0),
							aabb.position.y + (aabb.size.y if iy == 1 else 0.0),
							aabb.position.z + (aabb.size.z if iz == 1 else 0.0)
						)
						var wc: Vector3 = xf * corner
						var mn: Vector3 = box["min"]
						var mx: Vector3 = box["max"]
						box["min"] = Vector3(minf(mn.x, wc.x), minf(mn.y, wc.y), minf(mn.z, wc.z))
						box["max"] = Vector3(maxf(mx.x, wc.x), maxf(mx.y, wc.y), maxf(mx.z, wc.z))
						box["valid"] = true
	for c: Node in node.get_children():
		_accum_aabb(c, xf, box)


static func _polish_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mi.mesh != null:
			for i: int in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(i)
				if mat is StandardMaterial3D:
					var sm: StandardMaterial3D = (mat as StandardMaterial3D).duplicate()
					sm.roughness = maxf(sm.roughness, 0.58)
					sm.metallic = minf(sm.metallic, 0.35)
					mi.set_surface_override_material(i, sm)
	for c: Node in node.get_children():
		_polish_meshes(c)
