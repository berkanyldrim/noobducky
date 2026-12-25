shader_type spatial;
render_mode specular_disabled;

// from the theme, see look.gd; linear
uniform vec3 low_color;
uniform vec3 high_color;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

void fragment() {
	// The texture runs from .76 to 1.
	float patches = (texture(grain, p * 0.035).r - 0.76) / 0.24;
	float blades = (texture(grain, p * vec2(0.9, 0.35)).r - 0.76) / 0.24;
	ALBEDO = mix(low_color, high_color, smoothstep(0.25, 0.75, patches * 0.6 + blades * 0.4)) * (0.72 + 0.45 * blades);
	// Damp and shaded next to the water.
	ALBEDO *= mix(0.62, 1.0, smoothstep(3.7, 4.7, max(abs(p.x), abs(p.y))));
	ROUGHNESS = 1.0;
}
