shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
// Beams of light through the trees. The Compatibility renderer has no
// volumetric fog, so these are a few see-through sheets.

uniform vec3 color : source_color; // from the theme, see look.gd
uniform float strength = 0.2;
varying float seed;

void vertex() {
	seed = COLOR.r * 20.0;
}

void fragment() {
	float across = smoothstep(0.0, 0.5, UV.x) * smoothstep(1.0, 0.5, UV.x);
	float along = smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.35, UV.y);
	ALBEDO = color;
	ALPHA = across * along * strength * (0.65 + 0.35 * sin(TIME * 0.35 + seed));
}
