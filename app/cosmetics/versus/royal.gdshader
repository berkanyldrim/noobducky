shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(ratio, 1.0);
	vec3 c = mix(vec3(0.42, 0.03, 0.20), vec3(0.23, 0.02, 0.17), smoothstep(0.0, 0.7, length(p)));
	vec2 q = vec2(p.x + p.y, p.x - p.y) * 5.0; // a quilt with gold seams
	vec2 seam = abs(fract(q) - 0.5);
	float gold = smoothstep(0.482, 0.492, max(seam.x, seam.y));
	float shine = 0.55 + 0.45 * sin((p.x + p.y * 0.4) * 5.0 - time * 1.3);
	c = mix(c + 0.05 * (1.0 - 2.0 * max(seam.x, seam.y)), mix(vec3(0.62, 0.38, 0.10), vec3(1.0, 0.86, 0.45), shine), gold * 0.85);
	vec2 knot = fract(q + 0.5) - 0.5; // a stud where the seams cross
	c = mix(c, mix(vec3(0.85, 0.58, 0.18), vec3(1.0, 0.95, 0.70), shine), smoothstep(0.10, 0.08, length(knot)));
	COLOR = vec4(c, 1.0);
}
