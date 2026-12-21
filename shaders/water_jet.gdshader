shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform float time_speed = 18.0;
uniform float fan_opacity : hint_range(0.0, 1.0) = 0.68;
uniform float nozzle_tightness : hint_range(0.0, 1.0) = 0.5;
uniform vec4 core_color : source_color = vec4(0.95, 0.99, 1.0, 1.0);
uniform vec4 edge_color : source_color = vec4(0.60, 0.88, 1.0, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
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

void fragment() {
	// UV.x = across fan width (0..1, 0.5 = center), UV.y = along jet (0 = nozzle tip, 1 = impact end)
	float dist_edge = clamp(abs(UV.x - 0.5) * 2.0, 0.0, 1.0);
	float side_base = max(smoothstep(1.0, 0.12, dist_edge), 0.0001);
	float side_fade = pow(side_base, mix(1.2, 2.0, nozzle_tightness));

	// Fast scrolling pressurized water streaks along UV.y
	float s1 = noise(vec2(UV.x * mix(18.0, 6.0, nozzle_tightness), UV.y * 5.0 - TIME * time_speed));
	float s2 = noise(vec2(UV.x * mix(36.0, 12.0, nozzle_tightness) + 7.3, UV.y * 11.0 - TIME * time_speed * 1.45));
	float streak = clamp(s1 * 0.58 + s2 * 0.42, 0.0, 1.0);

	// Intense tight core right at the nozzle that fans out into frothy spray
	float start_fade = smoothstep(0.0, 0.05, UV.y);
	float end_fade = 1.0 - smoothstep(0.84, 1.0, UV.y);
	float core_mask = exp(-dist_edge * dist_edge * mix(4.5, 13.0, nozzle_tightness)) * (1.0 - UV.y * 0.48);

	vec3 col = mix(edge_color.rgb, core_color.rgb, clamp(core_mask + streak * 0.42, 0.0, 1.0));
	float density = side_fade * mix(0.42, 1.0, streak) * mix(0.82, 0.52, UV.y);
	float alpha = clamp((density + core_mask * 0.52) * start_fade * end_fade * fan_opacity, 0.0, 0.90);

	ALBEDO = col;
	ALPHA = alpha;
}
