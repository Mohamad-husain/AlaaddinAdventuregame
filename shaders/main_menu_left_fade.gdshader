shader_type canvas_item;

uniform vec4 fade_tint : source_color = vec4(0.025, 0.014, 0.008, 0.38);
uniform float fade_end : hint_range(0.3, 1.0) = 0.72;

void fragment() {
	float left_fade = 1.0 - smoothstep(0.0, fade_end, UV.x);
	COLOR = vec4(fade_tint.rgb, fade_tint.a * left_fade);
}
