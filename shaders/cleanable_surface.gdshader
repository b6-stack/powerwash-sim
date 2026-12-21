shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float use_detail_tex = 0.0;
uniform vec4 clean_color : source_color = vec4(0.85, 0.87, 0.90, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.24, 0.20, 0.14, 1.0);
uniform vec4 grime_accent : source_color = vec4(0.14, 0.17, 0.10, 1.0);
uniform float clean_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float dirt_roughness : hint_range(0.0, 1.0) = 0.92;
uniform float uv_scale = 1.0;
uniform int surface_style = 0; // 0: Plain, 1: Tile, 2: Brick, 3: Wood, 4: Stone, 5: Metal, 6: Foliage, 7: Siding, 8: Grate, 9: Soil, 10: Shingles, 11: PoolTile
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float vision_mode = 0.0; // 0: Normal, 1: Thermal B&W, 2: Wireframe Grime

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 get_world_uv(vec3 wp, vec3 wn) {
	vec3 an = abs(wn);
	if (an.y >= an.x && an.y >= an.z) {
		return wp.xz;
	} else if (an.x >= an.z) {
		return vec2(wp.z, wp.y);
	}
	return vec2(wp.x, wp.y);
}

vec3 compute_surface_detail(vec2 w_uv, vec3 base_col) {
	if (use_detail_tex > 0.5) {
		float detail = texture(detail_tex, w_uv * uv_scale * 0.55).r;
		return base_col * mix(0.45, 1.18, detail);
	}
	vec2 scaled = w_uv * uv_scale;
	if (surface_style == 5) {
		float brush = noise(vec2(scaled.x * 28.0, scaled.y * 3.0));
		return base_col * (0.92 + 0.14 * brush);
	} else if (surface_style == 6) {
		float leaf1 = noise(scaled * 14.0);
		float leaf2 = noise(scaled * 32.0);
		float clump = smoothstep(0.25, 0.80, leaf1 * 0.6 + leaf2 * 0.4);
		return mix(base_col * 0.55, base_col * 1.22, clump);
	} else if (surface_style == 8) {
		float slot = smoothstep(0.18, 0.24, fract(scaled.x * 14.0)) * smoothstep(0.18, 0.24, 1.0 - fract(scaled.x * 14.0));
		float bar = step(0.42, fract(scaled.y * 4.0)) * step(0.08, 1.0 - fract(scaled.y * 4.0));
		return mix(base_col * 0.95, base_col * 0.14, slot * (1.0 - bar));
	} else if (surface_style == 9) {
		float n1 = noise(scaled * 9.0);
		float n2 = noise(scaled * 24.0);
		float pebbles = smoothstep(0.72, 0.86, noise(scaled * 18.0));
		vec3 col = base_col * (0.72 + 0.42 * (n1 * 0.6 + n2 * 0.4));
		return mix(col, col * 1.38 + vec3(0.04, 0.03, 0.01), pebbles * 0.5);
	}
	return base_col;
}

void fragment() {
	vec3 mask_rgb = texture(mask_tex, UV).rgb;
	float clean_mask = mask_rgb.r;
	float sludge = mask_rgb.g;
	float foam = mask_rgb.b;
	vec2 w_uv = get_world_uv(v_world_pos, v_world_normal);

	float grime_pattern = noise(w_uv * 2.8) * 0.62 + noise(w_uv * 8.5) * 0.38;
	vec3 dirty_albedo = mix(dirt_color.rgb, grime_accent.rgb, smoothstep(0.32, 0.78, grime_pattern));
	vec3 sludge_albedo = dirt_color.rgb * vec3(0.46, 0.40, 0.30);
	dirty_albedo = mix(dirty_albedo, sludge_albedo, clamp(sludge * 1.15, 0.0, 1.0));
	vec3 detailed_clean = compute_surface_detail(w_uv, clean_color.rgb);

	float wet_edge = smoothstep(0.15, 0.55, clean_mask) * (1.0 - smoothstep(0.55, 0.95, clean_mask));
	vec3 base_albedo = mix(dirty_albedo, detailed_clean, clean_mask);
	base_albedo = mix(base_albedo, detailed_clean * 0.76, wet_edge * 0.45);

	float bubble = smoothstep(0.28, 0.78, noise(w_uv * 26.0) * 0.65 + noise(w_uv * 54.0) * 0.35);
	vec3 foam_col = mix(vec3(0.84, 0.92, 0.98), vec3(1.0, 1.0, 1.0), bubble);
	base_albedo = mix(base_albedo, foam_col, clamp(foam * 0.78 * (1.0 - clean_mask * 0.85), 0.0, 0.82));

	ALBEDO = mix(base_albedo, vec3(1.0), flash_amount * 0.65);

	float mat_rough = clean_roughness;
	if (surface_style == 5) {
		mat_rough = 0.24;
		METALLIC = mix(0.1, 0.68, clean_mask);
	} else if (surface_style == 8) {
		mat_rough = 0.30;
		METALLIC = mix(0.08, 0.58, clean_mask);
	} else if (surface_style == 11) {
		mat_rough = 0.14;
		METALLIC = 0.0;
	} else {
		METALLIC = 0.0;
	}
	float effective_dirt_rough = mix(dirt_roughness, 0.38, clamp(sludge, 0.0, 1.0));
	ROUGHNESS = mix(effective_dirt_rough, mat_rough, clean_mask);
	SPECULAR = mix(mix(0.15, 0.62, sludge), (surface_style == 11 ? 0.82 : 0.55), clean_mask);

	if (use_detail_tex > 0.5 && vision_mode < 0.5) {
		NORMAL_MAP = texture(detail_normal, w_uv * uv_scale * 0.55).rgb;
		NORMAL_MAP_DEPTH = mix(0.28, 0.92, clean_mask);
	}

	// Clean-o-Vision overrides: 1.0 = Thermal B&W, 2.0 = Wireframe Grime
	if (vision_mode > 0.5) {
		float grime = clamp((1.0 - clean_mask) * (1.0 + sludge * 0.45), 0.0, 1.0);
		float hot = smoothstep(0.06, 0.88, grime);
		if (vision_mode < 1.5) {
			// Thermal B&W: dark grayscale silhouette for clean areas; glowing white/hot grime only
			float luma = dot(base_albedo, vec3(0.299, 0.587, 0.114));
			float bg_bw = 0.04 + luma * 0.14;
			float heat = mix(bg_bw, 0.72 + sludge * 0.28, hot);
			ALBEDO = vec3(heat * 0.25);
			EMISSION = vec3(heat * (0.35 + hot * 0.85));
			ROUGHNESS = 0.95;
			METALLIC = 0.0;
			SPECULAR = 0.0;
		} else {
			// Wireframe Grime: dark void + crisp white 3D grid lines on clean areas; solid glowing grime
			vec2 g = abs(fract(w_uv * 2.2 - 0.5) - 0.5);
			float line_w = max(fwidth(w_uv.x * 2.2), fwidth(w_uv.y * 2.2));
			line_w = clamp(line_w * 1.15, 0.018, 0.095);
			float grid = 1.0 - smoothstep(0.0, line_w, min(g.x, g.y));
			// Also highlight thin tile seam edges along UV mesh borders
			vec2 ug = min(fract(UV * vec2(3.0, 2.0)), 1.0 - fract(UV * vec2(3.0, 2.0)));
			float edge = 1.0 - smoothstep(0.0, 0.025, min(ug.x, ug.y));
			float wire = clamp(max(grid * 0.75, edge * 0.9), 0.0, 1.0);
			vec3 wire_col = vec3(wire * 0.58);
			vec3 grime_col = vec3(0.95 + sludge * 0.05);
			ALBEDO = vec3(0.02);
			EMISSION = mix(wire_col, grime_col, hot);
			ROUGHNESS = 1.0;
			METALLIC = 0.0;
			SPECULAR = 0.0;
		}
	} else {
		EMISSION = vec3(0.0);
	}
}
