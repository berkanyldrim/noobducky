shader_type spatial;
render_mode ambient_light_disabled;

const int RIPPLES = 10;
uniform float now;
uniform float half_size = 3.72;
uniform vec4 ripples[RIPPLES]; // x, z, start time, strength
// from the theme, see look.gd; sRGB
uniform vec3 near_color;
uniform vec3 deep_color;
uniform vec3 vein_color;
uniform vec3 dark_color;
uniform vec3 sky_color : source_color;
uniform sampler2D caustics : repeat_enable, filter_linear_mipmap;
uniform sampler2D waves : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D mirror : source_color, repeat_disable, filter_linear; // see mirror.gd
uniform bool mirrored = false;
varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

void fragment() {
	vec2 q = abs(p) - (half_size - 1.1);
	float shore = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 1.1;
	vec2 push = vec2(0.0);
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
		push += d / max(l, 0.01) * k;
	}
	vec2 wave = texture(waves, p * 0.16 + now * vec2(0.012, 0.018)).xy + texture(waves, p * 0.23 - now * vec2(0.017, 0.009)).xy - 1.0;
	vec2 w = p + push * 0.12 + wave * 0.35;
	vec3 c = mix(near_color, deep_color, smoothstep(0.0, 2.4, -shore));
	c = mix(c, dark_color, texture(caustics, w * 0.09 + 0.4).r * 0.12);
	// Sunlight drawn into lines on the bottom: two nets drift over each other and only where both are bright is it light.
	float net = min(texture(caustics, w * 0.21 + now * vec2(0.014, 0.008)).r, texture(caustics, w * 0.17 - now * vec2(0.010, 0.015)).r + 0.25);
	c += vein_color * net * mix(0.42, 0.2, smoothstep(0.0, 2.6, -shore));
	c = mix(c, vec3(0.95, 1.0, 0.98), smoothstep(-0.17 + 0.05 * sin(p.x * 5.0 + p.y * 4.0 + now * 1.5), -0.05, shore) * 0.8);
	c = mix(c, vec3(1.0), clamp(ring, 0.0, 1.0) * 0.75);
	vec2 at = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + (wave * 0.05 + push * 0.03) * vec2(1.0, 0.6);
	vec4 above = mirrored ? texture(mirror, at) : vec4(0.0); // see-through where there is only sky
	float grazing = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	ALBEDO = mix(pow(c, vec3(2.2)), sky_color, mix(0.02, 0.5, grazing * grazing)); // the colours above are sRGB
	ALBEDO = mix(ALBEDO, above.rgb, smoothstep(0.35, 1.0, above.a) * mix(0.42, 0.75, grazing));
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wave.x + push.x, 0.0, wave.y + push.y, 0.0)).xyz * 0.5);
	ROUGHNESS = 0.12;
}

void light() {
	DIFFUSE_LIGHT = mix(vec3(0.42, 0.55, 0.68), vec3(1.0), ATTENUATION);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * pow(clamp(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0, 1.0), 220.0) * 0.8;
}
