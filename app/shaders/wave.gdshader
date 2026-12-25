shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A landing lights up the edges of the tiles around it, further and further out.

uniform vec3 color : source_color = vec3(1.0, 0.85, 0.45);
uniform vec2 from; // in tiles, from the middle of the board
uniform float far = 0.0; // how far it has come
uniform float strength = 0.0;

void fragment() {
	vec2 p = (UV - 0.5) * 6.0;
	vec2 cell = abs(fract(p) - 0.5);
	float edge = smoothstep(0.40, 0.49, max(cell.x, cell.y));
	vec2 middle = floor(p) + 0.5;
	float ring = smoothstep(1.1, 0.0, abs(length(middle - from) - far));
	ALBEDO = color;
	ALPHA = ring * (0.12 + edge) * strength;
}
