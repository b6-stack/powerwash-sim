shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec4 splash_color : source_color = vec4(0.92, 0.98, 1.0, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.62;
uniform float is_preview = 0.0; // 1.0 = subtle aiming guide ring, 0.0 = active pressurized splash foam

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 19.19);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	vec2 centered = (UV - 0.5) * 2.0; // -1..1
	float r = length(centered);

	if (is_preview > 0.5) {
		// Thin crisp fan-line preview reticle when aiming at a cleanable surface
		float ring = smoothstep(0.96, 0.88, r) * smoothstep(0.68, 0.78, r);
		float bar = exp(-centered.y * centered.y * 90.0) * smoothstep(0.96, 0.75, abs(centered.x));
		float alpha = clamp((ring * 0.45 + bar * 0.80) * opacity, 0.0, 0.85);
		ALBEDO = splash_color.rgb;
		ALPHA = alpha;
	} else {
		// Churning foamy whitewater impact flare radiating outward
		float angle = atan(centered.y, centered.x);
		float burst = noise(vec2(angle * 3.5, r * 4.5 - TIME * 14.0));
		float foam = smoothstep(1.0, 0.15, r) * mix(0.45, 1.25, burst);
		float hot_core = exp(-r * r * 7.5);
		ALBEDO = mix(vec3(0.75, 0.93, 1.0), vec3(1.0), clamp(hot_core + burst * 0.4, 0.0, 1.0));
		ALPHA = clamp((foam * 0.65 + hot_core * 0.7) * opacity, 0.0, 0.92);
	}
}
