shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// The shield around a chicken: clear in the middle, bright at the rim, with a
// lattice of planks running over it.

uniform float flash = 0.0; // 1 when it is hit

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	vec2 p = vec2(UV.x * 10.0, UV.y * 6.0);
	p.x += 0.5 * mod(floor(p.y), 2.0);
	vec2 q = abs(fract(p) - 0.5);
	float lattice = smoothstep(0.44, 0.49, max(q.x, q.y));
	float gleam = smoothstep(0.12, 0.0, abs(fract(TIME * 0.4) * 1.6 - 0.3 - UV.y));
	ALBEDO = mix(vec3(0.2, 0.62, 1.0), vec3(1.0, 0.97, 0.8), clamp(rim * 0.5 + gleam * 0.4 + flash, 0.0, 1.0));
	ALPHA = clamp(0.13 + rim * 0.85 + lattice * (0.22 + 0.25 * gleam) + flash * 0.6, 0.0, 0.95);
}
