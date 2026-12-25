shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * vec2(ratio, 1.0);
	vec3 c = mix(mix(vec3(0.47, 0.88, 0.84), vec3(1.0, 0.76, 0.70), rival), mix(vec3(0.62, 0.94, 0.89), vec3(1.0, 0.85, 0.78), rival), UV.y);
	for (int i = 0; i < 6; i++) {
		float n = float(i), t = time * 0.22 + n / 6.0, life = fract(t);
		vec2 at = vec2(hash(vec2(n, floor(t))) * ratio, hash(vec2(floor(t), n + 7.0)));
		float d = length((p - at) * vec2(1.0, 1.35)) - life * 0.42;
		float ring = smoothstep(0.014, 0.006, abs(d)) + 0.6 * smoothstep(0.012, 0.005, abs(d + 0.06));
		c = mix(c, vec3(1.0), clamp(ring, 0.0, 1.0) * (1.0 - life) * 0.8);
	}
	COLOR = vec4(c, 1.0);
}
