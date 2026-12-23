shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 4-layer splatmap weights packed in vertex COLOR:
// R = dry_loess, G = mud_road, B = gravel_rubble, A = autumn_grass
uniform bool has_pbr_textures = false;
uniform float uv_scale = 0.23;
uniform float detail_uv_scale = 0.70;
uniform float normal_strength = 0.75;
uniform float puddle_level = 0.52;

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

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_splat = COLOR;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec2 uv_a = wp * uv_scale;
	vec2 uv_b = wp * detail_uv_scale + vec2(3.7, 1.9);

	// Macro organic variation to break up any tiling
	float macro = fbm(wp * 0.14);
	float micro = fbm(wp * 1.45);
	float slope = clamp(1.0 - v_world_normal.y, 0.0, 1.0);

	// Normalize splat weights and blend extra gravel on steep slopes
	vec4 w = max(v_splat, vec4(0.0));
	w.b += smoothstep(0.14, 0.42, slope) * 0.65;
	float wsum = max(w.r + w.g + w.b + w.a, 0.0001);
	w /= wsum;

	vec3 albedo = vec3(0.45, 0.39, 0.30);
	vec3 n_tan = vec3(0.5, 0.5, 1.0);
	float rough = 0.90;

	if (has_pbr_textures) {
		// Dual-scale sampling eliminates repetition across wide loess valleys
		vec3 a_loess = mix(texture(tex_loess_albedo, uv_a).rgb, texture(tex_loess_albedo, uv_b).rgb, 0.28);
		vec3 a_mud = mix(texture(tex_mud_albedo, uv_a * 1.15).rgb, texture(tex_mud_albedo, uv_b).rgb, 0.25);
		vec3 a_gravel = mix(texture(tex_gravel_albedo, uv_a * 1.25).rgb, texture(tex_gravel_albedo, uv_b).rgb, 0.32);
		vec3 a_grass = mix(texture(tex_grass_albedo, uv_a * 1.1).rgb, texture(tex_grass_albedo, uv_b).rgb, 0.30);

		// Restrained cooler WWII cinema palette harmonizing (eliminates yellow glare)
		a_loess *= vec3(0.68, 0.65, 0.60);
		a_mud *= vec3(0.52, 0.50, 0.47);
		a_gravel *= vec3(0.66, 0.66, 0.65);
		a_grass *= vec3(0.56, 0.57, 0.46);

		albedo = a_loess * w.r + a_mud * w.g + a_gravel * w.b + a_grass * w.a;

		vec3 n_loess = texture(tex_loess_normal, uv_a).rgb;
		vec3 n_mud = texture(tex_mud_normal, uv_a * 1.15).rgb;
		vec3 n_gravel = texture(tex_gravel_normal, uv_a * 1.25).rgb;
		vec3 n_grass = texture(tex_grass_normal, uv_a * 1.1).rgb;
		n_tan = normalize((n_loess * w.r + n_mud * w.g + n_gravel * w.b + n_grass * w.a) * 2.0 - 1.0) * 0.5 + 0.5;

		float r_loess = texture(tex_loess_rough, uv_a).r;
		float r_mud = texture(tex_mud_rough, uv_a * 1.15).r;
		float r_gravel = texture(tex_gravel_rough, uv_a * 1.25).r;
		float r_grass = texture(tex_grass_rough, uv_a * 1.1).r;
		rough = clamp(r_loess * w.r + r_mud * w.g + r_gravel * w.b + r_grass * w.a, 0.68, 0.96);
	} else {
		// Rich procedural fallback before scanned CC0 PBR textures are loaded
		vec3 c_loess = mix(vec3(0.46, 0.38, 0.27), vec3(0.56, 0.47, 0.34), micro);
		vec3 c_mud = mix(vec3(0.24, 0.20, 0.15), vec3(0.34, 0.29, 0.22), micro);
		vec3 c_gravel = mix(vec3(0.36, 0.34, 0.30), vec3(0.49, 0.46, 0.40), micro);
		vec3 c_grass = mix(vec3(0.28, 0.31, 0.16), vec3(0.44, 0.40, 0.21), micro);
		albedo = c_loess * w.r + c_mud * w.g + c_gravel * w.b + c_grass * w.a;
		rough = clamp(0.92 * w.r + 0.72 * w.g + 0.88 * w.b + 0.86 * w.a, 0.68, 0.96);
		// Procedural normal perturbation from micro height
		float nx = fbm(wp * 2.4 + vec2(0.08, 0.0)) - fbm(wp * 2.4 - vec2(0.08, 0.0));
		float nz = fbm(wp * 2.4 + vec2(0.0, 0.08)) - fbm(wp * 2.4 - vec2(0.0, 0.08));
		n_tan = normalize(vec3(-nx * 2.4, -nz * 2.4, 1.0)) * 0.5 + 0.5;
	}

	// Macro tonal variation across the valley
	albedo *= mix(0.86, 1.12, macro);

	// Wet mud puddles on mud roads (G) and low-lying gullies: mirror-like specular reflection
	float low_mask = smoothstep(0.34, 0.06, v_world_pos.y);
	float mud_zone = clamp(w.g * 1.15 + low_mask * 0.45, 0.0, 1.0);
	float flat_mask = smoothstep(0.16, 0.02, slope);
	float p_noise = fbm(wp * 0.48 + vec2(11.3, 5.7));
	float puddle = smoothstep(puddle_level, puddle_level + 0.16, p_noise * mud_zone) * flat_mask;

	// Dark wet soil rim around puddles
	float wet_rim = smoothstep(puddle_level - 0.12, puddle_level + 0.04, p_noise * mud_zone) * flat_mask;
	albedo = mix(albedo, albedo * vec3(0.52, 0.48, 0.42), wet_rim * 0.65);
	albedo = mix(albedo, albedo * vec3(0.30, 0.29, 0.27), puddle * 0.80);

	// Standing water surface inside puddle: flat normal + ultra-low roughness
	n_tan = mix(n_tan, vec3(0.5, 0.5, 1.0), puddle * 0.92);
	rough = mix(rough, 0.28, wet_rim * 0.55);
	rough = mix(rough, 0.06, puddle);

	// Distance-attenuated normal strength: crisp closeup (<=10m: 0.75), smooth mid-far (10~28m -> 0.22)
	float cam_dist = length(VERTEX);
	float dist_k = 1.0 - smoothstep(10.0, 28.0, cam_dist);
	float n_depth = mix(0.22, normal_strength, dist_k);

	ALBEDO = albedo;
	NORMAL_MAP = n_tan;
	NORMAL_MAP_DEPTH = mix(n_depth, 0.08, puddle);
	ROUGHNESS = rough;
	SPECULAR = mix(0.32, 0.88, puddle);
	METALLIC = mix(0.0, 0.10, puddle);
}
