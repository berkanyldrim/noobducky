shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * vec2(ratio, 1.0);
	vec3 c = mix(vec3(0.03, 0.06, 0.20), vec3(0.06, 0.16, 0.30), UV.y);
	vec2 cell = floor(p * 22.0), star = fract(p * 22.0) - 0.5;
	float bright = step(0.86, hash(cell)) * (0.55 + 0.45 * sin(time * 1.5 + 40.0 * hash(cell + 5.0)));
	c += bright * smoothstep(0.10, 0.02, length(star));
	for (int i = 0; i < 3; i++) {
		float n = float(i);
		float y = 0.42 + 0.16 * n + 0.09 * sin(p.x * (3.0 + n) + time * 0.35 + n * 2.0) + 0.04 * sin(p.x * 8.0 - time * 0.5 + n);
		float up = y - UV.y;
		float veil = smoothstep(-0.02, 0.02, up) * exp(-max(up, 0.0) * 5.5) * (0.75 + 0.25 * sin(p.x * 38.0 + 4.0 * sin(p.x * 5.0 + time * 0.6)));
		c += mix(vec3(0.10, 0.62, 0.46), vec3(0.46, 0.22, 0.66), n * 0.5) * veil * 0.75;
	}
	COLOR = vec4(c, 1.0);
}
