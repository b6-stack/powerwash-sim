shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled;

// Dedicated see-through Clean-o-Vision shader:
//   - cull_back: properly culls back faces
//   - fog_disabled: keeps glowing grime & wireframe at 100% crisp full contrast up close!
//   - Short distance cutoff (6.0m fade -> 10.5m hard discard): prevents long-range landscape x-ray
//   - Mode 1 (Thermal):   Clean areas are completely invisible (discarded);
//                         remaining grime glows bright high-contrast neon amber/yellow-hot!
//   - Mode 2 (Wireframe): Clean areas are see-through with crisp bright cyan wireframe lines;
//                         remaining grime glows vivid hot orange-yellow!

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform float vision_mode = 1.0; // 1.0 = Thermal (invisible clean), 2.0 = See-through Wireframe
uniform float is_glass = 0.0;
uniform float is_completed = 0.0;
uniform float max_dist = 10.5;
uniform float fade_start = 6.0;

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
		// MODE 1: THERMAL — clean parts are 100% invisible; vivid thermal glow on grime!
		if (is_dirty < 0.05) {
			discard;
		}
		float pulse = 0.94 + 0.06 * sin(TIME * 4.5);
		// Cool thermal edge (magenta-orange) -> blazing yellow-white core on thick grime/sludge
		vec3 thin_col = vec3(1.0, 0.36, 0.14);
		vec3 thick_col = vec3(1.0, 0.94, 0.22);
		vec3 grime_col = mix(thin_col, thick_col, clamp(is_dirty * 0.85 + sludge * 0.55, 0.0, 1.0));
		ALBEDO = grime_col * (1.05 + 0.35 * is_dirty) * pulse;
		ALPHA = clamp((0.82 + is_dirty * 0.18) * dist_fade, 0.0, 1.0);
	} else {
		// MODE 2: WIREFRAME — crisp cyan see-through grid + hot neon orange/yellow grime!
		if (is_dirty >= 0.05) {
			vec3 grime_col = mix(vec3(1.0, 0.32, 0.18), vec3(1.0, 0.92, 0.22), clamp(is_dirty * 0.75 + sludge * 0.55, 0.0, 1.0));
			ALBEDO = grime_col * 1.15;
			ALPHA = clamp((0.86 + is_dirty * 0.14) * dist_fade, 0.0, 1.0);
		} else {
			vec2 w_uv = get_world_uv(v_world_pos, v_world_normal);
			vec2 g = abs(fract(w_uv * 2.0 - 0.5) - 0.5);
			float fw = max(fwidth(w_uv.x * 2.0), fwidth(w_uv.y * 2.0));
			float lw = clamp(fw * 1.35, 0.022, 0.090);
			float grid = 1.0 - smoothstep(0.0, lw, min(g.x, g.y));

			vec2 uv_cell = is_glass > 0.5 ? UV : fract(UV * vec2(3.0, 2.0));
			vec2 ug = min(uv_cell, 1.0 - uv_cell);
			float edge = 1.0 - smoothstep(0.0, 0.026, min(ug.x, ug.y));

			float wire = max(grid * 0.70, edge * 0.95);
			if (wire < 0.08) {
				discard;
			}
			float fade = mix(0.76, 0.22, is_completed) * dist_fade;
			ALBEDO = mix(vec3(0.24, 0.86, 1.0), vec3(0.45, 0.65, 0.78), is_completed);
			ALPHA = clamp(wire * fade, 0.0, 0.82);
		}
	}
}
