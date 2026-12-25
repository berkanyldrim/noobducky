shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

const int RIPPLES = 10;
uniform float now;
uniform float half_size = 3.72;
uniform vec4 ripples[RIPPLES]; // x, z, start time, strength
// from the theme, see look.gd; sRGB
uniform vec3 near_color;
uniform vec3 deep_color;
uniform vec3 vein_color;
uniform vec3 dark_color;
varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

vec2 hash(vec2 c) {
	c = vec2(dot(c, vec2(127.1, 311.7)), dot(c, vec2(269.5, 183.3)));
	return fract(sin(c) * 43758.5453);
}

// Distance to the border between two drifting cells.
float cell(vec2 u) {
	vec2 i = floor(u), f = fract(u);
	float a = 9.0, b = 9.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = 0.5 + 0.42 * sin(now * 0.9 + 6.28 * hash(i + g));
			float d = length(g + o - f);
			if (d < a) {
				b = a;
				a = d;
			} else if (d < b) {
				b = d;
			}
		}
	}
	return b - a;
}

void fragment() {
	vec2 q = abs(p) - (half_size - 1.1);
	float shore = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 1.1;
	vec2 w = p;
	float ring = 0.0;
	for (int i = 0; i < RIPPLES; i++) {
		float age = now - ripples[i].z;
		if (age < 0.0 || age > 2.2) {
			continue;
		}
		vec2 d = p - ripples[i].xy;
		float l = length(d), s = (l - age * 1.25) * 9.0;
		float k = ripples[i].w * exp(-s * s * 0.35) * (1.0 - age / 2.2);
		ring += k;
		w += d / max(l, 0.01) * k * 0.12;
	}
	vec3 c = mix(near_color, deep_color, smoothstep(0.0, 2.4, -shore));
	w += 0.07 * vec2(sin(p.y * 2.0 + now), cos(p.x * 2.2 + now * 0.8));
	c = mix(c, vein_color, (1.0 - smoothstep(0.0, 0.13, cell(w * 1.15))) * 0.42);
	c = mix(c, dark_color, (1.0 - smoothstep(0.0, 0.35, cell(w * 0.6 + 4.0))) * 0.13);
	c = mix(c, vec3(0.95, 1.0, 0.98), smoothstep(-0.17 + 0.05 * sin(p.x * 5.0 + p.y * 4.0 + now * 1.5), -0.05, shore) * 0.8);
	c = mix(c, vec3(1.0), clamp(ring, 0.0, 1.0) * 0.75);
	ALBEDO = pow(c, vec3(2.2)); // the colours above are sRGB
}

void light() {
	DIFFUSE_LIGHT = mix(vec3(0.42, 0.55, 0.68), vec3(1.0), ATTENUATION);
}
