extends TestCase
## Tripo 3D 资产管线与归档清单单元测试（content M2）。


func test_tripo_catalog_valid() -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tools/jinbei_asset_catalog.json"))
	assert_true(raw is Dictionary, "jinbei_asset_catalog.json 应为 Dictionary")
	var cat: Dictionary = raw as Dictionary
	var assets: Array = cat.get("assets", []) as Array
	assert_ge(float(assets.size()), 10.0, "至少包含 10 件 M2 核心资产")
	var style: String = str(cat.get("style_suffix", ""))
	assert_gt(float(style.length()), 20.0, "应有统一美术风格后缀")
	var seen: Dictionary = {}
	for a_v: Variant in assets:
		var a: Dictionary = a_v as Dictionary
		var slug: String = str(a.get("slug", ""))
		assert_gt(float(slug.length()), 2.0, "slug 非空")
		assert_false(seen.has(slug), "slug 不重复: " + slug)
		seen[slug] = true
		assert_gt(float(a.get("target_height_m", 0.0)), 0.05, "target_height_m > 0.05: " + slug)
		var full_prompt: String = str(a.get("prompt", "")) + ", " + style
		assert_true(full_prompt.length() <= 1024, "prompt 长度 <= 1024: " + slug)


func test_tripo_manifest_and_glb_headers() -> void:
	var manifest_path: String = "res://assets/models/tripo/manifest.json"
	assert_true(FileAccess.file_exists(manifest_path), "应存在归档 manifest.json")
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	assert_true(raw is Dictionary, "manifest.json 应为 Dictionary")
	var assets: Dictionary = (raw as Dictionary).get("assets", {}) as Dictionary
	assert_ge(float(assets.size()), 8.0, "至少归档 8 件核心资产")

	var required_core: Array[String] = [
		"eighth_route_infantry", "dadao_assault", "hmg_team", "jp_infantry_squad",
		"jp_supply_truck", "jp_sidecar_moto", "type92_infantry_gun", "jp_brick_blockhouse",
	]
	for slug: String in required_core:
		assert_has(assets, slug, "缺少核心资产: " + slug)

	for slug_v: Variant in assets.keys():
		var slug: String = str(slug_v)
		var entry: Dictionary = assets[slug] as Dictionary
		var res_path: String = str(entry.get("glb_res_path", ""))
		assert_true(res_path.begins_with("res://assets/models/tripo/"), "glb_res_path 合法: " + slug)
		assert_true(FileAccess.file_exists(res_path), "GLB 文件存在: " + res_path)
		assert_gt(float(entry.get("target_height_m", 0.0)), 0.05, "target_height_m 合法: " + slug)
		assert_has(entry, "facing_yaw_deg", "缺少 facing_yaw_deg: " + slug)
		assert_gt(float(str(entry.get("sha256", "")).length()), 32.0, "sha256 非空: " + slug)

		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(res_path)
		assert_ge(float(bytes.size()), 20.0, "GLB 至少 20 字节: " + slug)
		assert_true(bytes.size() <= 8 * 1024 * 1024, "GLB 单文件应 <= 8MB: " + slug)
		assert_eq(str(entry.get("pipeline", "")), "multiview_blender", "应为多视图+Blender精修管线: " + slug)
		# 验证 glTF 2.0 魔数与声明长度
		var magic: String = bytes.slice(0, 4).get_string_from_ascii()
		assert_eq(magic, "glTF", "GLB 魔数应为 glTF: " + slug)
		var version: int = bytes.decode_u32(4)
		var declared_len: int = bytes.decode_u32(8)
		assert_eq(version, 2, "GLB 版本应为 2: " + slug)
		assert_eq(declared_len, bytes.size(), "GLB 声明长度与文件一致: " + slug)
		# 确保已去除 Godot 不支持的 KHR_mesh_quantization
		var chunk0_len: int = bytes.decode_u32(12)
		var gltf_text: String = bytes.slice(20, 20 + chunk0_len).get_string_from_utf8()
		assert_false(gltf_text.contains("KHR_mesh_quantization"), "GLB 不应含 KHR_mesh_quantization: " + slug)
