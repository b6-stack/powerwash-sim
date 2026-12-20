shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec4 clean_color : source_color = vec4(0.85, 0.87, 0.90, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.24, 0.20, 0.14, 1.0);
uniform vec4 grime_accent : source_color = vec4(0.14, 0.17, 0.10, 1.0);
uniform float clean_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float dirt_roughness : hint_range(0.0, 1.0) = 0.92;
uniform float uv_scale = 4.0;
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

// Simple procedural value noise for organic dirt variation without extra textures.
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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * noise(p);
		p *= 2.05;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	float clean_mask = texture(mask_tex, UV).r;
	float grime_pattern = fbm(UV * uv_scale * 3.0);
	vec3 dirty_albedo = mix(dirt_color.rgb, grime_accent.rgb, smoothstep(0.35, 0.75, grime_pattern));

	// Subtle micro-variation on clean surface too.
	float clean_var = noise(UV * uv_scale * 6.0) * 0.06 - 0.03;
	vec3 clean_albedo = clamp(clean_color.rgb + clean_var, 0.0, 1.0);

	ALBEDO = mix(dirty_albedo, clean_albedo, clean_mask);
	ALBEDO = mix(ALBEDO, vec3(1.0), flash_amount * 0.65);
	ROUGHNESS = mix(dirt_roughness, clean_roughness, clean_mask);
	SPECULAR = mix(0.15, 0.55, clean_mask);
}
