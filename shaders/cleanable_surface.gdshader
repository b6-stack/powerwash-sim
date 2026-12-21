shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec4 clean_color : source_color = vec4(0.85, 0.87, 0.90, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.24, 0.20, 0.14, 1.0);
uniform vec4 grime_accent : source_color = vec4(0.14, 0.17, 0.10, 1.0);
uniform float clean_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float dirt_roughness : hint_range(0.0, 1.0) = 0.92;
uniform float uv_scale = 1.0; // World-space scale multiplier (1.0 = real-world meters)
uniform int surface_style = 0; // 0: Plain, 1: Tile, 2: Brick, 3: Wood, 4: Stone, 5: Metal, 6: Foliage, 7: Siding, 8: Grate, 9: Soil, 10: Shingles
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
	vec2 scaled = w_uv * uv_scale;
	if (surface_style == 1) {
		// Real-world aligned Patio Tiles (0.5m x 0.5m tiles at uv_scale=2.0)
		vec2 cell = floor(scaled);
		vec2 f = fract(scaled);
		float edge = smoothstep(0.0, 0.05, f.x) * smoothstep(0.0, 0.05, f.y)
			* smoothstep(0.0, 0.05, 1.0 - f.x) * smoothstep(0.0, 0.05, 1.0 - f.y);
		float tint = 0.90 + 0.16 * hash21(cell);
		float speck = 0.95 + 0.10 * noise(scaled * 6.0);
		return mix(base_col * 0.52, base_col * tint * speck, edge);
	} else if (surface_style == 2) {
		// Staggered Brick with crisp mortar aligned in world space
		vec2 b_uv = vec2(scaled.x * 2.2, scaled.y * 5.2);
		float row = floor(b_uv.y);
		b_uv.x += mod(row, 2.0) * 0.5;
		vec2 cell = floor(b_uv);
		vec2 f = fract(b_uv);
		float mortar = smoothstep(0.0, 0.08, f.x) * smoothstep(0.0, 0.11, f.y)
			* smoothstep(0.0, 0.08, 1.0 - f.x) * smoothstep(0.0, 0.11, 1.0 - f.y);
		float tint = 0.85 + 0.25 * hash21(cell);
		float grain = 0.93 + 0.14 * noise(b_uv * 4.0);
		return mix(base_col * 0.62, base_col * tint * grain, mortar);
	} else if (surface_style == 3) {
		// Wood Planks & Organic Grain
		vec2 w_coord = vec2(scaled.x * 1.4, scaled.y * 4.5);
		float plank = floor(w_coord.y);
		float seam = smoothstep(0.0, 0.06, fract(w_coord.y)) * smoothstep(0.0, 0.06, 1.0 - fract(w_coord.y));
		float grain = sin(w_coord.y * 14.0 + noise(vec2(w_coord.x * 2.5, w_coord.y * 0.5)) * 5.5) * 0.5 + 0.5;
		float tint = 0.88 + 0.18 * hash21(vec2(plank, 3.0));
		return mix(base_col * 0.48, base_col * tint * (0.86 + 0.20 * grain), seam);
	} else if (surface_style == 4) {
		// Chiseled Stone / Concrete Blocks
		float n1 = noise(scaled * 4.0);
		float n2 = noise(scaled * 14.0);
		return base_col * (0.84 + 0.24 * (n1 * 0.65 + n2 * 0.35));
	} else if (surface_style == 5) {
		// Brushed / Powder-Coated Metal
		float brush = noise(vec2(scaled.x * 28.0, scaled.y * 3.0));
		return base_col * (0.92 + 0.14 * brush);
	} else if (surface_style == 6) {
		// Layered Foliage / Hedge Leaves
		float leaf1 = noise(scaled * 14.0);
		float leaf2 = noise(scaled * 32.0);
		float clump = smoothstep(0.25, 0.80, leaf1 * 0.6 + leaf2 * 0.4);
		return mix(base_col * 0.55, base_col * 1.22, clump);
	} else if (surface_style == 7) {
		// Horizontal Clapboard House Siding
		float row_f = fract(scaled.y * 5.2);
		float lap = smoothstep(0.0, 0.14, row_f);
		float shade = mix(0.76, 1.06, row_f);
		float grain = 0.96 + 0.08 * noise(vec2(scaled.x * 3.0, scaled.y * 26.0));
		return base_col * mix(0.60, shade * grain, lap);
	} else if (surface_style == 8) {
		// Slotted Metal Drain Grate
		float slot = smoothstep(0.18, 0.24, fract(scaled.x * 14.0)) * smoothstep(0.18, 0.24, 1.0 - fract(scaled.x * 14.0));
		float bar = step(0.42, fract(scaled.y * 4.0)) * step(0.08, 1.0 - fract(scaled.y * 4.0));
		float open_slot = slot * (1.0 - bar);
		return mix(base_col * 0.95, base_col * 0.14, open_slot);
	} else if (surface_style == 9) {
		// Rich Garden Mulch / Soil
		float n1 = noise(scaled * 9.0);
		float n2 = noise(scaled * 24.0);
		float pebbles = smoothstep(0.72, 0.86, noise(scaled * 18.0));
		vec3 col = base_col * (0.72 + 0.42 * (n1 * 0.6 + n2 * 0.4));
		return mix(col, col * 1.38 + vec3(0.04, 0.03, 0.01), pebbles * 0.5);
	} else if (surface_style == 10) {
		// Architectural Roof Shingles
		vec2 s_uv = vec2(scaled.x * 3.6, scaled.y * 4.5);
		float row = floor(s_uv.y);
		s_uv.x += mod(row, 2.0) * 0.5;
		vec2 cell = floor(s_uv);
		vec2 f = fract(s_uv);
		float seam = smoothstep(0.0, 0.05, f.x) * smoothstep(0.0, 0.09, f.y)
			* smoothstep(0.0, 0.05, 1.0 - f.x);
		float tint = 0.86 + 0.24 * hash21(cell);
		float grit = 0.92 + 0.16 * noise(s_uv * 9.0);
		return mix(base_col * 0.45, base_col * tint * grit, seam);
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
	// Thickened sloshed-down sludge looks darker, heavier, and wetter
	vec3 sludge_albedo = dirt_color.rgb * vec3(0.46, 0.40, 0.30);
	dirty_albedo = mix(dirty_albedo, sludge_albedo, clamp(sludge * 1.15, 0.0, 1.0));
	vec3 detailed_clean = compute_surface_detail(w_uv, clean_color.rgb);

	// Subtle transition rim where water meets grime
	float wet_edge = smoothstep(0.15, 0.55, clean_mask) * (1.0 - smoothstep(0.55, 0.95, clean_mask));
	vec3 base_albedo = mix(dirty_albedo, detailed_clean, clean_mask);
	base_albedo = mix(base_albedo, detailed_clean * 0.76, wet_edge * 0.45);

	// Bubbly soap foam overlay
	float bubble = smoothstep(0.28, 0.78, noise(w_uv * 26.0) * 0.65 + noise(w_uv * 54.0) * 0.35);
	vec3 foam_col = mix(vec3(0.84, 0.92, 0.98), vec3(1.0, 1.0, 1.0), bubble);
	base_albedo = mix(base_albedo, foam_col, clamp(foam * 0.78 * (1.0 - clean_mask * 0.85), 0.0, 0.82));

	ALBEDO = mix(base_albedo, vec3(1.0), flash_amount * 0.65);
	float mat_rough = clean_roughness;
	if (surface_style == 5) {
		mat_rough = 0.25;
		METALLIC = mix(0.1, 0.68, clean_mask);
	} else if (surface_style == 8) {
		mat_rough = 0.32;
		METALLIC = mix(0.08, 0.58, clean_mask);
	} else {
		METALLIC = 0.0;
	}
	float effective_dirt_rough = mix(dirt_roughness, 0.38, clamp(sludge, 0.0, 1.0));
	ROUGHNESS = mix(effective_dirt_rough, mat_rough, clean_mask);
	SPECULAR = mix(mix(0.15, 0.62, sludge), 0.55, clean_mask);
}
