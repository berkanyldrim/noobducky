shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * vec2(ratio, 1.0);
	vec3 c = mix(vec3(1.0, 0.78, 0.87), vec3(1.0, 0.92, 0.94), UV.y);
	for (int i = 0; i < 26; i++) {
		float n = float(i), size = mix(0.018, 0.042, hash(vec2(n, 3.0)));
		vec2 at = vec2(hash(vec2(n, 1.0)) * (ratio + 0.2) - 0.1 + 0.06 * sin(time * 0.8 + n), 1.3 * fract(hash(vec2(n, 2.0)) + time * size) - 0.15);
		float a = time * (0.5 + hash(vec2(n, 4.0))) + n;
		vec2 q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (p - at) / size;
		q.x *= 1.9 + 0.5 * q.y; // a petal: round at one end, narrow at the other
		float petal = smoothstep(1.0, 0.9, length(q));
		c = mix(c, mix(vec3(0.95, 0.42, 0.63), vec3(1.0, 0.68, 0.80), 0.5 - 0.5 * q.y), petal * 0.92);
	}
	COLOR = vec4(c, 1.0);
}
