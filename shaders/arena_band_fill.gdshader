shader_type canvas_item;

uniform float zoom = 3.333333;
uniform vec2 focus = vec2(0.5, 0.69);
uniform float art_band_top = 0.54;
uniform float art_band_bottom = 0.84;
uniform float edge_softness = 0.006;
uniform vec4 fill_tint : source_color = vec4(0.38, 0.33, 0.47, 1.0);

void fragment() {
	vec2 zoomed_uv = (UV - vec2(0.5)) / zoom + focus;
	vec4 atmospheric_fill = texture(TEXTURE, clamp(zoomed_uv, vec2(0.0), vec2(1.0))) * fill_tint;
	vec4 original_background = texture(TEXTURE, UV);
	float band_mask = smoothstep(art_band_top, art_band_top + edge_softness, UV.y)
		* (1.0 - smoothstep(art_band_bottom - edge_softness, art_band_bottom, UV.y));
	COLOR = mix(atmospheric_fill, original_background, band_mask) * COLOR;
}
