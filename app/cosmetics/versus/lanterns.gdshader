shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * vec2(ratio, 1.0);
	vec3 c = mix(vec3(0.08, 0.06, 0.24), vec3(0.30, 0.17, 0.42), UV.y);
	for (int i = 0; i < 14; i++) {
		float n = float(i), size = mix(0.018, 0.055, hash(vec2(n, 3.0)));
		vec2 at = vec2(hash(vec2(n, 1.0)) * ratio + 0.03 * sin(time * 0.7 + n), 1.2 - 1.4 * fract(hash(vec2(n, 2.0)) + time * size * 0.7));
		vec2 q = (p - at) / size;
		c += vec3(1.0, 0.48, 0.14) * 0.20 * exp(-dot(q, q) * 0.22);
		q.x /= 0.80 - 0.18 * q.y; // wider at the top
		float body = smoothstep(1.0, 0.82, max(abs(q.x), abs(q.y) * 0.85));
		c = mix(c, mix(vec3(1.0, 0.45, 0.18), vec3(1.0, 0.86, 0.45), smoothstep(-0.9, 1.0, q.y)), body);
	}
	COLOR = vec4(c, 1.0);
}
