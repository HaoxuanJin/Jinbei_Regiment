shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// M3.6 晋北黄土高原电影级深秋晴空 PBR 地形着色器（Headquarters: WWII 写实标杆）：
// - 四层 Splatmap（R=dry_loess, G=mud_road, B=gravel_rubble, A=autumn_grass）
// - 陡崖三平面投影（零拉伸）+ 水平黄土沉积层理 + 纵向雨水冲刷沟纹与缝隙 AO
// - 真实弯曲土路双车辙（由 UV2 = (signed_road_dist, road_arc_s) 驱动法线与轮胎压痕）
// - 像素级抗锯齿贴地半透明战术六角网格（完美顺应每处陡崖、沟壑与车辙起伏）

uniform bool has_pbr_textures = false;
uniform float uv_scale = 0.24;
uniform float detail_uv_scale = 0.78;
uniform float normal_strength = 0.92;

uniform bool show_hex_grid = true;
uniform float hex_grid_alpha = 0.24;
uniform int board_width = 14;
uniform int board_height = 10;

uniform sampler2D tex_loess_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_loess_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_loess_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D tex_mud_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_mud_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_mud_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D tex_gravel_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_gravel_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_gravel_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D tex_grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_splat;
varying vec2 v_road_uv;

const float SQRT3 = 1.7320508075688772;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.07 + vec2(17.1, 31.7);
		a *= 0.5;
	}
	return v;
}

float ridged_noise(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		float n = 1.0 - abs(vnoise(p) * 2.0 - 1.0);
		v += a * n * n;
		p = rot * p * 2.13 + vec2(9.3, 21.7);
		a *= 0.48;
	}
	return v;
}

vec3 sample_triplanar_rgb(sampler2D tex, vec3 wpos, vec3 wnorm, float scale) {
	vec3 blend = pow(abs(wnorm), vec3(4.0));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);
	vec3 cx = texture(tex, wpos.zy * scale).rgb;
	vec3 cy = texture(tex, wpos.xz * scale).rgb;
	vec3 cz = texture(tex, wpos.xy * scale).rgb;
	return cx * blend.x + cy * blend.y + cz * blend.z;
}

float sample_triplanar_r(sampler2D tex, vec3 wpos, vec3 wnorm, float scale) {
	vec3 blend = pow(abs(wnorm), vec3(4.0));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);
	float cx = texture(tex, wpos.zy * scale).r;
	float cy = texture(tex, wpos.xz * scale).r;
	float cz = texture(tex, wpos.xy * scale).r;
	return cx * blend.x + cy * blend.y + cz * blend.z;
}

// Pointy-top hex edge distance (SIZE = 1.0), matching HexLayout.gd
float hex_edge_distance(vec2 wp, out ivec2 offset_coord) {
	float qf = (SQRT3 / 3.0) * wp.x - (1.0 / 3.0) * wp.y;
	float rf = (2.0 / 3.0) * wp.y;
	float sf = -qf - rf;
	float q = round(qf);
	float r = round(rf);
	float s = round(sf);
	float dq = abs(q - qf);
	float dr = abs(r - rf);
	float ds = abs(s - sf);
	if (dq > dr && dq > ds) {
		q = -r - s;
	} else if (dr > ds) {
		r = -q - s;
	}
	int iq = int(q);
	int ir = int(r);
	int col = iq + (ir - (ir & 1)) / 2;
	offset_coord = ivec2(col, ir);
	vec2 center = vec2(SQRT3 * (q + r * 0.5), 1.5 * r);
	vec2 p = abs(wp - center);
	float apothem = SQRT3 * 0.5;
	return apothem - max(p.x, dot(p, vec2(0.5, SQRT3 * 0.5)));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_splat = COLOR;
	v_road_uv = UV2;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec2 uv_a = wp * uv_scale;
	vec2 uv_b = wp * detail_uv_scale + vec2(3.7, 1.9);

	float macro = fbm(wp * 0.15);
	float mid_var = fbm(wp * 0.52 + vec2(7.3, -4.1));
	float micro = fbm(wp * 1.85);
	float slope = clamp(1.0 - v_world_normal.y, 0.0, 1.0);
	float cliff_mask = smoothstep(0.14, 0.48, slope);
	float steep_cliff = smoothstep(0.28, 0.65, slope);

	// 道路精确遮罩（由 UV2 连续无符号距离与弧长驱动，杜绝跨三角形变号伪影）
	float road_abs = max(v_road_uv.x, 0.0);
	float road_arc = v_road_uv.y;
	float road_edge_noise = (mid_var - 0.5) * 0.09;
	float road_mask = 1.0 - smoothstep(0.32, 0.52, road_abs + road_edge_noise);
	float shoulder_mask = smoothstep(0.28, 0.42, road_abs) * (1.0 - smoothstep(0.44, 0.66, road_abs));

	// 归一化 4 通道权重，并强化陡坡碎石与精确道路层
	vec4 w = max(v_splat, vec4(0.0));
	w.g = max(w.g * 0.45, road_mask * 1.35);
	w.b += smoothstep(0.18, 0.50, slope) * 0.52 + shoulder_mask * 0.32;
	w.a *= (1.0 - cliff_mask * 0.85) * (1.0 - road_mask * 0.92);
	float wsum = max(w.r + w.g + w.b + w.a, 0.0001);
	w /= wsum;

	vec3 albedo = vec3(0.56, 0.46, 0.33);
	vec3 n_tan = vec3(0.5, 0.5, 1.0);
	float rough = 0.90;

	if (has_pbr_textures) {
		// 双尺度采样 + 陡崖三平面投影（彻底消除崖壁纹理拉伸）
		vec3 a_loess_p = mix(texture(tex_loess_albedo, uv_a).rgb, texture(tex_loess_albedo, uv_b).rgb, 0.30);
		vec3 a_loess_tri = sample_triplanar_rgb(tex_loess_albedo, v_world_pos, v_world_normal, uv_scale * 1.45);
		vec3 a_loess = mix(a_loess_p, a_loess_tri, cliff_mask * 0.85);

		vec3 a_mud = mix(texture(tex_mud_albedo, uv_a * 1.15).rgb, texture(tex_mud_albedo, uv_b * 1.25).rgb, 0.28);

		vec3 a_gravel_p = mix(texture(tex_gravel_albedo, uv_a * 1.3).rgb, texture(tex_gravel_albedo, uv_b).rgb, 0.34);
		vec3 a_gravel_tri = sample_triplanar_rgb(tex_gravel_albedo, v_world_pos, v_world_normal, uv_scale * 1.65);
		vec3 a_gravel = mix(a_gravel_p, a_gravel_tri, cliff_mask * 0.80);

		vec3 a_grass = mix(texture(tex_grass_albedo, uv_a * 1.1).rgb, texture(tex_grass_albedo, uv_b).rgb, 0.30);

		// 深秋明朗晴空晋北干爽黄土高原写实色调（暖黄土、干尘土路、灰黄碎石、枯秋草）
		a_loess *= vec3(1.06, 0.94, 0.74);
		a_mud *= vec3(0.96, 0.86, 0.69);
		a_gravel *= vec3(0.94, 0.86, 0.73);
		a_grass *= vec3(0.84, 0.74, 0.46);

		albedo = a_loess * w.r + a_mud * w.g + a_gravel * w.b + a_grass * w.a;

		vec3 n_loess_p = texture(tex_loess_normal, uv_a).rgb;
		vec3 n_loess_tri = sample_triplanar_rgb(tex_loess_normal, v_world_pos, v_world_normal, uv_scale * 1.45);
		vec3 n_loess = mix(n_loess_p, n_loess_tri, cliff_mask * 0.85);
		vec3 n_mud = texture(tex_mud_normal, uv_a * 1.15).rgb;
		vec3 n_gravel_p = texture(tex_gravel_normal, uv_a * 1.3).rgb;
		vec3 n_gravel_tri = sample_triplanar_rgb(tex_gravel_normal, v_world_pos, v_world_normal, uv_scale * 1.65);
		vec3 n_gravel = mix(n_gravel_p, n_gravel_tri, cliff_mask * 0.80);
		vec3 n_grass = texture(tex_grass_normal, uv_a * 1.1).rgb;
		vec3 n_detail = mix(texture(tex_loess_normal, uv_b * 1.2).rgb, n_loess_tri, cliff_mask * 0.60);
		vec3 n_base = (n_loess * w.r + n_mud * w.g + n_gravel * w.b + n_grass * w.a) * 2.0 - 1.0;
		vec3 n_det = (n_detail * 2.0 - 1.0) * 0.35;
		n_tan = normalize(n_base + vec3(n_det.xy, 0.0)) * 0.5 + 0.5;

		float r_loess = mix(texture(tex_loess_rough, uv_a).r, sample_triplanar_r(tex_loess_rough, v_world_pos, v_world_normal, uv_scale * 1.45), cliff_mask * 0.85);
		float r_mud = texture(tex_mud_rough, uv_a * 1.15).r;
		float r_gravel = mix(texture(tex_gravel_rough, uv_a * 1.3).r, sample_triplanar_r(tex_gravel_rough, v_world_pos, v_world_normal, uv_scale * 1.65), cliff_mask * 0.80);
		float r_grass = texture(tex_grass_rough, uv_a * 1.1).r;
		rough = clamp(r_loess * w.r + r_mud * w.g + r_gravel * w.b + r_grass * w.a, 0.82, 0.97);
	} else {
		vec3 c_loess = mix(vec3(0.50, 0.40, 0.27), vec3(0.66, 0.55, 0.38), micro);
		vec3 c_mud = mix(vec3(0.45, 0.37, 0.26), vec3(0.58, 0.49, 0.36), micro);
		vec3 c_gravel = mix(vec3(0.42, 0.38, 0.31), vec3(0.56, 0.50, 0.41), micro);
		vec3 c_grass = mix(vec3(0.34, 0.33, 0.17), vec3(0.50, 0.43, 0.22), micro);
		albedo = c_loess * w.r + c_mud * w.g + c_gravel * w.b + c_grass * w.a;
		rough = clamp(0.93 * w.r + 0.86 * w.g + 0.91 * w.b + 0.89 * w.a, 0.82, 0.97);
		float nx = fbm(wp * 2.6 + vec2(0.07, 0.0)) - fbm(wp * 2.6 - vec2(0.07, 0.0));
		float nz = fbm(wp * 2.6 + vec2(0.0, 0.07)) - fbm(wp * 2.6 - vec2(0.0, 0.07));
		n_tan = normalize(vec3(-nx * 2.8, -nz * 2.8, 1.0)) * 0.5 + 0.5;
	}

	// =========================================================================
	// 1. 黄土陡崖水平沉积层理 + 纵向雨水冲刷棱沟（Loess Cliff Erosion & Strata）
	// =========================================================================
	float strata_coord = v_world_pos.y * 6.2 + macro * 1.35 + mid_var * 0.45;
	float strata_band = fbm(vec2(strata_coord, (wp.x - wp.y) * 0.18));
	float fine_strata = sin(strata_coord * 5.5 + micro * 2.0) * 0.5 + 0.5;

	// 纵向冲刷棱脊（沿斜坡水平方向高频起伏）
	float rill_raw = ridged_noise(wp * 2.85 + vec2(macro * 1.6, -macro * 1.2));
	float rill_crevice = smoothstep(0.28, 0.78, rill_raw);
	float rill_dx = ridged_noise(wp * 2.85 + vec2(0.045, 0.0) + vec2(macro * 1.6, -macro * 1.2)) - rill_raw;
	float rill_dz = ridged_noise(wp * 2.85 + vec2(0.0, 0.045) + vec2(macro * 1.6, -macro * 1.2)) - rill_raw;

	vec3 loess_light = vec3(0.74, 0.62, 0.44);
	vec3 loess_mid = vec3(0.56, 0.44, 0.29);
	vec3 loess_clay = vec3(0.39, 0.29, 0.19);
	vec3 cliff_col = mix(loess_clay, loess_mid, smoothstep(0.22, 0.62, strata_band));
	cliff_col = mix(cliff_col, loess_light, smoothstep(0.58, 0.88, fine_strata) * 0.52);

	// 陡崖颜色融合 + 冲刷缝隙阴影压暗 + 崖顶干土亮边
	albedo = mix(albedo, cliff_col * mix(0.74, 1.14, rill_crevice), cliff_mask * 0.78);
	float rim_dust = smoothstep(0.10, 0.24, slope) * (1.0 - smoothstep(0.24, 0.44, slope));
	albedo = mix(albedo, loess_light * 1.06, rim_dust * 0.26);

	// 崖壁法线雕刻（在世界空间构建纵向冲刷棱与水平层理台阶，再投影至视图切线空间，四面崖壁均精确无畸变）
	vec3 n_unpack = n_tan * 2.0 - 1.0;
	vec3 world_perturb = vec3(-rill_dx * 5.2 * cliff_mask, (fine_strata - 0.5) * 0.42 * steep_cliff, -rill_dz * 5.2 * cliff_mask);
	vec3 view_perturb = (VIEW_MATRIX * vec4(world_perturb, 0.0)).xyz;
	n_unpack.x += dot(TANGENT, view_perturb);
	n_unpack.y += dot(BINORMAL, view_perturb);

	// =========================================================================
	// 2. 真实弯曲黄土公路双车辙（Curving Rutted Dirt Highway）
	// =========================================================================
	if (road_abs < 0.72) {
		float wobble = sin(road_arc * 1.25) * 0.016 + (mid_var - 0.5) * 0.022;
		float d_track = abs(road_abs - (0.175 + wobble));

		// 车辙凹槽 + 轮胎压实横纹
		float rut_groove = exp(-pow(d_track / 0.068, 2.0)) * road_mask;
		float tread = 0.5 + 0.5 * sin(road_arc * 11.5 + mid_var * 3.0);
		float center_crown = exp(-pow(road_abs / 0.105, 2.0)) * road_mask;
		float outer_berm = exp(-pow((road_abs - 0.36) / 0.085, 2.0));

		// 车辙内稍深压实黄土，路心与路肩泛浅干尘
		vec3 dry_dust = vec3(0.68, 0.59, 0.44);
		vec3 compacted_rut = vec3(0.41, 0.33, 0.23);
		albedo = mix(albedo, dry_dust, (center_crown * 0.38 + outer_berm * 0.28) * road_mask);
		albedo = mix(albedo, compacted_rut, rut_groove * (0.48 + 0.14 * tread));

		// 车辙微浮雕（物理车辙已由网格法线呈现，此处叠加轮胎碾压微颗粒与横纹）
		float tread_ripple = (tread - 0.5) * 0.24 * rut_groove;
		n_unpack.xy += vec2(tread_ripple, -tread_ripple) * 0.55;
		rough = mix(rough, 0.80, rut_groove * 0.55);
	}

	// =========================================================================
	// 3. 宏观明暗层次 + 深沟/崖底缝隙自然压暗（Cavity / Gully AO）
	// =========================================================================
	albedo *= mix(0.87, 1.13, macro);
	float gully_ao = smoothstep(0.32, -0.22, v_world_pos.y);
	albedo *= mix(1.0, 0.78, gully_ao * 0.65);
	// 高粱地地表深褐腐殖土压暗（衬托高粱秆层次）
	albedo *= mix(1.0, 0.84, w.a * 0.45);

	// =========================================================================
	// 4. 像素级抗锯齿贴地半透明六角网格（Seamless Ground-Conforming Hex Grid）
	// =========================================================================
	vec3 grid_emission = vec3(0.0);
	if (show_hex_grid && hex_grid_alpha > 0.001) {
		ivec2 off_c;
		float d_edge = hex_edge_distance(wp, off_c);
		// fwidth 在均匀分支内求导，避免棋盘边缘 2x2 像素块接缝瑕疵
		float fw = max(fwidth(d_edge), 0.004);
		if (off_c.x >= 0 && off_c.x < board_width && off_c.y >= 0 && off_c.y < board_height) {
			float line_w = 0.011;
			float grid_line = 1.0 - smoothstep(line_w, line_w + fw * 1.45, d_edge);
			// 远距离柔和淡出，避免摩尔纹
			float cam_d_grid = length(VERTEX);
			float grid_fade = 1.0 - smoothstep(26.0, 48.0, cam_d_grid);
			vec3 grid_col = vec3(0.95, 0.91, 0.81);
			float g_w = grid_line * hex_grid_alpha * grid_fade;
			albedo = mix(albedo, grid_col, g_w);
			grid_emission = grid_col * g_w * 0.10;
		}
	}

	// 距离衰减法线强度（近景锐利雕塑感，中远景防噪点闪烁）
	float cam_dist = length(VERTEX);
	float dist_k = 1.0 - smoothstep(12.0, 32.0, cam_dist);
	float n_depth = mix(0.34, normal_strength, dist_k);
	n_tan = normalize(n_unpack) * 0.5 + 0.5;

	ALBEDO = albedo;
	EMISSION = grid_emission;
	NORMAL_MAP = n_tan;
	NORMAL_MAP_DEPTH = n_depth;
	ROUGHNESS = rough;
	SPECULAR = 0.24;
	METALLIC = 0.0;
}
