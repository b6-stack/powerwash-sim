shader_type canvas_item;

// Soft optical-lens vignette shown while Clean-o-Vision is active
uniform vec4 tint_color : source_color = vec4(0.04, 0.09, 0.16, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.62;
uniform float softness : hint_range(0.1, 1.0) = 0.58;

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * vec2(1.15, 1.0);
	float d = length(centered);
	float vig = smoothstep(0.32, 0.32 + softness, d);
	COLOR = vec4(tint_color.rgb, vig * intensity);
}
