shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled;

// Dedicated see-through Clean-o-Vision shader:
//   - cull_back: properly culls back faces
//   - fog_disabled: keeps grime & wireframe readable against cool muted slate depth fog
//   - Soft, eye-friendly customizable palettes (Soft Blue, Mint Sage, Warm Sand)
//   - Short distance cutoff (6.0m fade -> 10.5m hard discard): prevents long-range landscape x-ray

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform float vision_mode = 1.0; // 1.0 = Thermal (invisible clean), 2.0 = See-through Wireframe
uniform float is_glass = 0.0;
uniform float is_completed = 0.0;
uniform float max_dist = 10.5;
uniform float fade_start = 6.0;
uniform vec3 grime_low = vec3(0.36, 0.70, 0.96);
uniform vec3 grime_high = vec3(0.76, 0.92, 1.00);
uniform vec3 wire_col = vec3(0.34, 0.58, 0.78);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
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
	float dist = distance(v_world_pos, CAMERA_POSITION_WORLD);
	if (dist > max_dist) {
		discard;
	}
	float dist_fade = 1.0 - smoothstep(fade_start, max_dist, dist);

	vec3 mask_rgb = texture(mask_tex, UV).rgb;
	float clean_mask = mask_rgb.r;
	float sludge = mask_rgb.g;

	float dirt_amt = clamp((1.0 - clean_mask) * (1.0 + sludge * 0.45), 0.0, 1.0);
	float is_dirty = smoothstep(0.08, 0.24, dirt_amt) * (1.0 - is_completed);

	if (vision_mode < 1.5) {
		// MODE 1: SOFT THERMAL — clean parts 100% invisible; calm high-contrast grime glow
		if (is_dirty < 0.05) {
			discard;
		}
		float gentle_pulse = 0.96 + 0.04 * sin(TIME * 2.8);
		vec3 gcol = mix(grime_low, grime_high, clamp(is_dirty * 0.75 + sludge * 0.45, 0.0, 1.0));
		ALBEDO = gcol * gentle_pulse;
		ALPHA = clamp((0.76 + is_dirty * 0.20) * dist_fade, 0.0, 0.94);
	} else {
		// MODE 2: WIREFRAME — see-through soft grid + calm glowing grime
		if (is_dirty >= 0.05) {
			vec3 gcol = mix(grime_low, grime_high, clamp(is_dirty * 0.75 + sludge * 0.45, 0.0, 1.0));
			ALBEDO = gcol;
			ALPHA = clamp((0.80 + is_dirty * 0.16) * dist_fade, 0.0, 0.94);
		} else {
			vec2 w_uv = get_world_uv(v_world_pos, v_world_normal);
			vec2 g = abs(fract(w_uv * 2.0 - 0.5) - 0.5);
			float fw = max(fwidth(w_uv.x * 2.0), fwidth(w_uv.y * 2.0));
			float lw = clamp(fw * 1.30, 0.020, 0.085);
			float grid = 1.0 - smoothstep(0.0, lw, min(g.x, g.y));

			vec2 uv_cell = is_glass > 0.5 ? UV : fract(UV * vec2(3.0, 2.0));
			vec2 ug = min(uv_cell, 1.0 - uv_cell);
			float edge = 1.0 - smoothstep(0.0, 0.024, min(ug.x, ug.y));

			float wire = max(grid * 0.62, edge * 0.88);
			if (wire < 0.08) {
				discard;
			}
			float fade = mix(0.62, 0.18, is_completed) * dist_fade;
			ALBEDO = mix(wire_col, vec3(0.42, 0.52, 0.62), is_completed);
			ALPHA = clamp(wire * fade, 0.0, 0.68);
		}
	}
}
