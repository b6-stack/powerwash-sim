shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Dedicated see-through Clean-o-Vision shader:
//   Mode 1 (Thermal B&W): Clean areas are completely invisible (discarded);
//                         ONLY remaining dirty pixels populate, glowing high-contrast white/hot!
//   Mode 2 (Wireframe):   Clean areas are completely see-through with razor-thin wireframe lines;
//                         remaining dirty pixels render solid & glowing brightly.

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform float vision_mode = 1.0; // 1.0 = Thermal B&W (invisible clean), 2.0 = See-through Wireframe
uniform float is_glass = 0.0;
uniform float is_completed = 0.0;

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
	vec3 mask_rgb = texture(mask_tex, UV).rgb;
	float clean_mask = mask_rgb.r;
	float sludge = mask_rgb.g;

	// Any pixel not yet fully clean (matches CleanableSurface completion logic < 0.85)
	float dirt_amt = clamp((1.0 - clean_mask) * (1.0 + sludge * 0.45), 0.0, 1.0);
	// Treat nearly-clean pixels (< 0.14 remaining) as invisible so only REAL dirty spots pop!
	float is_dirty = smoothstep(0.10, 0.28, dirt_amt) * (1.0 - is_completed);

	if (vision_mode < 1.5) {
		// MODE 1: THERMAL B&W — clean parts are 100% invisible (discarded)!
		if (is_dirty < 0.05) {
			discard;
		}
		// High-contrast glowing white/silver thermal beacon (warm-white pulse on heavy sludge)
		float pulse = 0.90 + 0.10 * sin(TIME * 5.0);
		vec3 grime_col = mix(vec3(0.95, 0.97, 1.0), vec3(1.0, 0.86, 0.55), clamp(sludge * 1.4, 0.0, 1.0));
		ALBEDO = grime_col * (0.85 + 0.35 * is_dirty) * pulse;
		ALPHA = clamp(0.65 + is_dirty * 0.35, 0.0, 1.0);
	} else {
		// MODE 2: WIREFRAME — clean parts are completely see-through with crisp wireframe edges only!
		if (is_dirty >= 0.05) {
			// Solid glowing grime spot stands out unmistakably inside the wireframe
			vec3 grime_col = mix(vec3(1.0, 1.0, 1.0), vec3(1.0, 0.82, 0.45), clamp(sludge * 1.4, 0.0, 1.0));
			ALBEDO = grime_col;
			ALPHA = clamp(0.75 + is_dirty * 0.25, 0.0, 1.0);
		} else {
			vec2 w_uv = get_world_uv(v_world_pos, v_world_normal);
			vec2 g = abs(fract(w_uv * 2.0 - 0.5) - 0.5);
			float fw = max(fwidth(w_uv.x * 2.0), fwidth(w_uv.y * 2.0));
			float lw = clamp(fw * 1.2, 0.015, 0.075);
			float grid = 1.0 - smoothstep(0.0, lw, min(g.x, g.y));

			// Mesh UV panel border edge
			vec2 uv_cell = is_glass > 0.5 ? UV : fract(UV * vec2(3.0, 2.0));
			vec2 ug = min(uv_cell, 1.0 - uv_cell);
			float edge = 1.0 - smoothstep(0.0, 0.020, min(ug.x, ug.y));

			float wire = max(grid * 0.55, edge * 0.85);
			if (wire < 0.08) {
				discard;
			}
			// Completed parts stay super faint so active dirty parts stand out immediately
			float fade = mix(0.42, 0.14, is_completed);
			ALBEDO = vec3(0.78, 0.86, 0.94);
			ALPHA = clamp(wire * fade, 0.0, 0.55);
		}
	}
}
