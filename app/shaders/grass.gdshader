shader_type spatial;
render_mode specular_disabled;

// from the theme, see look.gd; linear
uniform vec3 low_color;
uniform vec3 high_color;
varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 u) {
	vec2 i = floor(u), f = smoothstep(0.0, 1.0, fract(u));
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float n = noise(p * 1.1) * 0.6 + noise(p * 3.1) * 0.4;
	ALBEDO = mix(low_color, high_color, smoothstep(0.3, 0.7, n));
	ROUGHNESS = 1.0;
}
