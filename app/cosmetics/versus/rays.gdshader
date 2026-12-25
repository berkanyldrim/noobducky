shader_type canvas_item;

uniform float ratio = 1.0; // width / height
uniform float time;
uniform float rival; // 1 on the rival's half: free backgrounds then change colour

void fragment() {
	vec2 p = (UV - 0.5) * vec2(ratio, 1.0);
	float a = atan(p.y, p.x) / TAU * 24.0 + time * 0.25;
	float edge = fwidth(p.x) * 24.0 / TAU / max(length(p), 0.02);
	float ray = smoothstep(-edge, edge, abs(fract(a) - 0.5) - 0.25);
	vec3 low = mix(vec3(1.0, 0.78, 0.15), vec3(0.56, 0.84, 0.95), rival);
	vec3 high = mix(vec3(1.0, 0.86, 0.36), vec3(0.72, 0.91, 0.98), rival);
	COLOR = vec4(mix(low, high, ray), 1.0);
}
