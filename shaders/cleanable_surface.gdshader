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
uniform int surface_style = 0; // 0: Plain, 1: Tile, 2: Brick, 3: Wood, 4: Stone, 5: Metal, 6: Foliage, 7: Siding, 8: Grate, 9: Soil, 10: Shingles, 11: PoolTile, 12: Carpet
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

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
	} else if (surface_style == 12) {
		// Plush woven carpet fibers with crisp decorative border frame & subtle pile variation
		float weave_x = 0.5 + 0.5 * sin(scaled.x * 95.0);
		float weave_y = 0.5 + 0.5 * sin(scaled.y * 95.0);
		float pile = noise(scaled * 22.0) * 0.6 + noise(scaled * 58.0) * 0.4;
		float tufted = mix(0.82, 1.14, pile * 0.72 + (weave_x * weave_y) * 0.28);
		return base_col * tufted;
	}
	return base_col;
}

void fragment() {
	vec4 mask_rgba = texture(mask_tex, UV);
	float clean_mask = mask_rgba.r;
	float sludge = mask_rgba.g;
	float foam = mask_rgba.b;
	float wet = clamp(mask_rgba.a, 0.0, 1.0); // Evaporating dampness (NOT grime!)
	vec2 w_uv = get_world_uv(v_world_pos, v_world_normal);

	// Surface-specific grime texture & pattern (streaks on siding/roofs, rust speckles on metal,
	// moss blooms on brick/stone, grain mildew on wood, mineral scale/algae on pool tiles, lint on carpet!)
	float grime_pattern = noise(w_uv * 2.8) * 0.62 + noise(w_uv * 8.5) * 0.38;
	vec3 dirty_albedo = mix(dirt_color.rgb, grime_accent.rgb, smoothstep(0.32, 0.78, grime_pattern));
	if (surface_style == 1) {
		// Tile: tracked mud blotches + fine grit speckles
		float grit = smoothstep(0.68, 0.88, noise(w_uv * 22.0));
		dirty_albedo = mix(dirty_albedo, dirt_color.rgb * 0.62, grit * 0.45);
	} else if (surface_style == 2 || surface_style == 4) {
		// Brick & Stone: broad urban soot + patchy creeping moss/lichen blooms
		float soot = noise(w_uv * 1.9);
		float moss = smoothstep(0.56, 0.80, noise(w_uv * 5.8 + vec2(3.7, 1.9)) * 0.65 + noise(w_uv * 14.0) * 0.35);
		dirty_albedo = mix(dirt_color.rgb * mix(0.75, 1.15, soot), grime_accent.rgb, moss * 0.85);
	} else if (surface_style == 3) {
		// Wood: grain-aligned weathered gray mildew + mossy streaks
		float streak = noise(vec2(w_uv.x * 10.5, w_uv.y * 2.2)) * 0.65 + noise(w_uv * 7.0) * 0.35;
		dirty_albedo = mix(dirt_color.rgb, grime_accent.rgb, smoothstep(0.38, 0.76, streak));
	} else if (surface_style == 5 || surface_style == 8) {
		// Metal & Grate: pitted orange-brown rust speckles + dark oily streaks
		float rust_patch = smoothstep(0.42, 0.76, noise(w_uv * 4.5) * 0.55 + noise(w_uv * 16.5) * 0.45);
		float oil_streak = smoothstep(0.55, 0.84, noise(vec2(w_uv.x * 8.0, w_uv.y * 2.0)));
		dirty_albedo = mix(grime_accent.rgb, dirt_color.rgb, rust_patch);
		dirty_albedo = mix(dirty_albedo, vec3(0.08, 0.08, 0.09), oil_streak * 0.45);
	} else if (surface_style == 7 || surface_style == 10) {
		// Siding & Shingles: vertical rainwater dirt streaks + green mildew/algae runs
		float rain = noise(vec2(w_uv.x * 7.5, w_uv.y * 1.35)) * 0.7 + noise(vec2(w_uv.x * 18.0, w_uv.y * 3.0)) * 0.3;
		dirty_albedo = mix(dirt_color.rgb * 0.88, grime_accent.rgb, smoothstep(0.40, 0.78, rain));
	} else if (surface_style == 11) {
		// PoolTile: chalky calcium scale rings + teal-green algae blooms
		float algae = smoothstep(0.44, 0.78, noise(w_uv * 4.8) * 0.6 + noise(w_uv * 13.0) * 0.4);
		float scale_crust = smoothstep(0.62, 0.86, noise(w_uv * 19.0 + vec2(2.3, 5.1)));
		dirty_albedo = mix(dirt_color.rgb, grime_accent.rgb, algae * 0.85);
		dirty_albedo = mix(dirty_albedo, vec3(0.66, 0.68, 0.64), scale_crust * 0.38);
	} else if (surface_style == 12) {
		// Filthy carpet: matted mud stains + scattered junk/crumb/lint flecks!
		float lint = smoothstep(0.76, 0.88, noise(w_uv * 26.0));
		float crumbs = smoothstep(0.82, 0.92, noise(w_uv * 42.0 + vec2(4.1, 7.3)));
		dirty_albedo = mix(dirty_albedo, vec3(0.56, 0.52, 0.46), lint * 0.45);
		dirty_albedo = mix(dirty_albedo, vec3(0.14, 0.11, 0.08), crumbs * 0.68);
	}
	vec3 sludge_albedo = dirt_color.rgb * vec3(0.46, 0.40, 0.30);
	dirty_albedo = mix(dirty_albedo, sludge_albedo, clamp(sludge * 1.15, 0.0, 1.0));
	vec3 detailed_clean = compute_surface_detail(w_uv, clean_color.rgb);

	float wet_edge = smoothstep(0.15, 0.55, clean_mask) * (1.0 - smoothstep(0.55, 0.95, clean_mask));
	vec3 base_albedo = mix(dirty_albedo, detailed_clean, clean_mask);
	// Realistic damp-to-evaporation darkening (carpet holds deeper dampness than hard stone!)
	float damp_darken = surface_style == 12 ? 0.64 : 0.74;
	base_albedo *= mix(1.0, damp_darken, wet);
	base_albedo = mix(base_albedo, detailed_clean * 0.78, wet_edge * 0.32);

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
	} else if (surface_style == 12) {
		mat_rough = 0.96; // Soft matte dry carpet
		METALLIC = 0.0;
	} else {
		METALLIC = 0.0;
	}
	float effective_dirt_rough = mix(dirt_roughness, 0.38, clamp(sludge, 0.0, 1.0));
	float dry_rough = mix(effective_dirt_rough, mat_rough, clean_mask);
	float wet_rough = surface_style == 12 ? 0.52 : 0.14;
	ROUGHNESS = mix(dry_rough, wet_rough, wet);
	float dry_spec = mix(mix(0.15, 0.62, sludge), (surface_style == 11 ? 0.82 : (surface_style == 12 ? 0.08 : 0.55)), clean_mask);
	SPECULAR = mix(dry_spec, (surface_style == 12 ? 0.38 : 0.88), wet);

	if (use_detail_tex > 0.5) {
		NORMAL_MAP = texture(detail_normal, w_uv * uv_scale * 0.55).rgb;
		NORMAL_MAP_DEPTH = mix(0.28, 0.92, clean_mask);
	}
}
