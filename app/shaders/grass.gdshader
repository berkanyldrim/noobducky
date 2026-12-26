shader_type spatial;
render_mode specular_disabled;

// from the theme, see look.gd; linear
uniform vec3 low_color;
uniform vec3 high_color;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D blades : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D bumps : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D ground : repeat_disable, filter_linear;
uniform vec4 area; // the part of the lawn that `ground` covers
varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

void fragment() {
	float patches = (texture(grain, p * 0.035).r - 0.76) / 0.24;
	float near = texture(blades, p * 0.42).r;
	float far = texture(blades, p * 0.11).r;
	vec3 grass = mix(low_color, high_color, smoothstep(0.2, 0.8, patches * 0.6 + near * 0.5)) * (0.35 + 0.75 * near + 0.45 * far);
	vec2 at = (p - area.xy) / area.zw;
	vec2 g = at == clamp(at, 0.0, 1.0) ? texture(ground, at).rg : vec2(1.0, 0.0);
	// Earth as light as the theme's grass, but brown.
	float light = min(dot(high_color, vec3(0.45)) + 0.05, 0.32);
	vec3 earth = vec3(1.0, 0.62, 0.34) * light * (0.45 + 0.8 * far * near + 0.3 * near);
	ALBEDO = mix(grass, earth, smoothstep(0.3, 0.7, g.g + (near - 0.6) * 0.5)) * g.r;
	NORMAL_MAP = texture(bumps, p * 0.42).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	ROUGHNESS = 1.0;
}
