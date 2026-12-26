shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A light that lies on one tile. Moves have corners and an icon; danger has a
// closed frame, with arrows along the way of a strike or squares that close in.

uniform vec3 color : source_color;
uniform sampler2D icon : source_color, filter_linear_mipmap, repeat_disable;
uniform int kind = 0; // 0 a move, 1 arrows, 2 closing in
uniform float turn = 0.0; // of the icon
uniform vec2 way = vec2(0.0, 1.0); // where the arrows run, a unit long
uniform float beat = 1.0; // how fast it breathes

float box(vec2 p, float half_size, float corner) {
	vec2 q = abs(p) - half_size + corner;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}

float line(float d, float width) {
	return smoothstep(0.022, -0.022, abs(d) - width);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float wave = 0.5 + 0.5 * sin(TIME * 4.0 * beat);
	float edge = box(p, 0.92, 0.17);
	float inside = smoothstep(0.02, -0.02, edge);
	float white = 0.0;
	float fill = 0.0;
	if (kind == 0) {
		fill = inside * (0.34 + 0.4 * smoothstep(-0.45, 0.0, edge) + 0.1 * wave);
		float corners = smoothstep(0.33, 0.38, min(abs(p.x), abs(p.y)));
		white = line(box(p, 0.80 + 0.03 * wave, 0.14), 0.045) * corners;
		vec2 q = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * p / 0.62;
		if (max(abs(q.x), abs(q.y)) < 1.0) {
			white = max(white, texture(icon, q * 0.5 + 0.5).a);
		}
		// A gleam runs across now and then.
		white += inside * 0.35 * smoothstep(0.16, 0.0, abs(p.x + p.y * 0.5 - fract(TIME * 0.35) * 6.0 + 2.0));
	} else {
		float frame = line(box(p, 0.85, 0.12), 0.06);
		fill = max(frame, inside * (0.3 + 0.12 * wave));
		if (kind == 1) {
			// On a diagonal the lane reaches into the corners; the frame stays square.
			vec2 q = vec2(p.x * way.y - p.y * way.x, dot(p, way));
			float lane = smoothstep(0.44, 0.40, abs(q.x)) * inside;
			fill = max(fill, lane * 0.62);
			float along = fract(q.y + abs(q.x) * 0.8 - TIME * 0.9) - 0.5;
			white = lane * smoothstep(0.34, 0.30, abs(q.x)) * smoothstep(0.13, 0.09, abs(along));
		} else {
			float k = fract(TIME * 0.8);
			white = line(box(p, mix(0.78, 0.2, k), 0.1), 0.035) * smoothstep(0.0, 0.25, k);
			k = fract(TIME * 0.8 + 0.5);
			white = max(white, line(box(p, mix(0.78, 0.2, k), 0.1), 0.035) * smoothstep(0.0, 0.25, k));
		}
	}
	white = clamp(white, 0.0, 1.0);
	ALBEDO = mix(color, vec3(1.0), white * 0.92);
	ALPHA = clamp(max(fill, white), 0.0, 1.0);
}
