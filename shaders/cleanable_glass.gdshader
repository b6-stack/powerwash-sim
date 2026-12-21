shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec4 clean_color : source_color = vec4(0.80, 0.92, 0.98, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.36, 0.33, 0.26, 1.0);
uniform vec4 grime_accent : source_color = vec4(0.24, 0.28, 0.20, 1.0);
uniform float clean_roughness : hint_range(0.0, 1.0) = 0.05;
uniform float dirt_roughness : hint_range(0.0, 1.0) = 0.86;
uniform float uv_scale = 1.0;
uniform int surface_style = 0;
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

void fragment() {
	vec3 mask_rgb = texture(mask_tex, UV).rgb;
	float clean_mask = mask_rgb.r;
	float sludge = mask_rgb.g;
	float foam = mask_rgb.b;
	vec2 w_uv = get_world_uv(v_world_pos, v_world_normal) * uv_scale;

	// Hard-water streaks + hazy dust grime film that partially obscures the interior
	float streak = noise(vec2(w_uv.x * 7.5, w_uv.y * 1.4));
	float blotch = noise(w_uv * 3.8) * 0.65 + noise(w_uv * 11.0) * 0.35;
	float grime_density = clamp(blotch * 0.72 + streak * 0.42, 0.0, 1.0);
	vec3 dirty_col = mix(dirt_color.rgb, grime_accent.rgb, smoothstep(0.32, 0.80, grime_density));
	dirty_col = mix(dirty_col, dirt_color.rgb * vec3(0.45, 0.38, 0.28), clamp(sludge * 1.15, 0.0, 1.0));
	float dirty_alpha = mix(0.78, 0.95, grime_density);
	dirty_alpha = max(dirty_alpha, clamp(0.86 + sludge * 0.12, 0.0, 0.98));

	// Crisp blue-tinted glass with gentle Fresnel reflection when clean (NaN-safe for Metal)
	float fresnel = pow(max(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 0.0001), 3.0);
	float clean_alpha = mix(0.08, 0.28, fresnel);

	float wet_edge = smoothstep(0.18, 0.55, clean_mask) * (1.0 - smoothstep(0.55, 0.92, clean_mask));
	vec3 base_albedo = mix(dirty_col, clean_color.rgb, clean_mask);
	base_albedo = mix(base_albedo, vec3(0.92, 0.97, 1.0), wet_edge * 0.42);
	float foam_vis = clamp(foam * 0.76 * (1.0 - clean_mask * 0.85), 0.0, 0.85);
	base_albedo = mix(base_albedo, vec3(0.94, 0.97, 1.0), foam_vis);

	ALBEDO = mix(base_albedo, vec3(1.0), flash_amount * 0.70);
	ALPHA = clamp(mix(dirty_alpha, clean_alpha, clean_mask) + wet_edge * 0.14 + foam_vis * 0.28 + flash_amount * 0.35, 0.08, 0.98);
	ROUGHNESS = mix(mix(dirt_roughness, 0.36, sludge), clean_roughness, clean_mask);
	SPECULAR = mix(0.25, 0.92, clean_mask);
	METALLIC = 0.0;

	if (vision_mode > 0.5) {
		float grime = clamp((1.0 - clean_mask) * (1.0 + sludge * 0.45), 0.0, 1.0);
		float hot = smoothstep(0.06, 0.88, grime);
		if (vision_mode < 1.5) {
			ALBEDO = vec3(0.05);
			EMISSION = vec3(mix(0.0, 0.92 + sludge * 0.08, hot));
			ALPHA = clamp(mix(0.06, 0.92, hot), 0.05, 0.96);
		} else {
			vec2 border = min(UV, 1.0 - UV);
			float frame = 1.0 - smoothstep(0.0, 0.025, min(border.x, border.y));
			vec2 g = abs(fract(w_uv * 2.2 - 0.5) - 0.5);
			float line_w = clamp(max(fwidth(w_uv.x * 2.2), fwidth(w_uv.y * 2.2)) * 1.15, 0.018, 0.095);
			float grid = 1.0 - smoothstep(0.0, line_w, min(g.x, g.y));
			float wire = max(frame * 0.95, grid * 0.55);
			ALBEDO = vec3(0.02);
			EMISSION = mix(vec3(wire * 0.62), vec3(0.98), hot);
			ALPHA = clamp(max(wire * 0.72, hot * 0.94), 0.04, 0.96);
		}
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	} else {
		EMISSION = vec3(0.0);
	}
}
