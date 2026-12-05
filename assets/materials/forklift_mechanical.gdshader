shader_type spatial;

uniform sampler2D palette_color : source_color, filter_nearest, repeat_disable;
uniform sampler2D palette_finish : filter_nearest, repeat_disable;
uniform sampler2D detail_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool wheel_surface = false;

varying vec3 part_position;
varying vec3 part_normal;

void vertex() {
	part_position = VERTEX;
	part_normal = NORMAL;
}

void fragment() {
	vec3 base = texture(palette_color, UV).rgb;
	vec3 finish = texture(palette_finish, UV).rgb;
	vec3 n = abs(normalize(part_normal));
	ALBEDO = base;
	ROUGHNESS = finish.g;
	METALLIC = finish.b;

	if (wheel_surface) {
		float around_axle = atan(part_position.y, part_position.z + 0.00001) / TAU;
		vec3 tread = texture(detail_map, vec2(around_axle * 7.0, part_position.x * 5.0)).rgb;
		vec3 sidewall = texture(detail_map, part_position.zy * 4.8 + vec2(0.21, 0.16)).rgb;
		vec3 detail = mix(tread, sidewall, smoothstep(0.60, 0.97, n.x));
		float rubber = smoothstep(0.51, 0.63, finish.g) * (1.0 - smoothstep(0.035, 0.09, base.r));
		float dust = smoothstep(0.09, 0.72, detail.g) * rubber;
		ALBEDO = mix(base, base * (0.69 + detail.r * 0.54), rubber);
		ALBEDO = mix(ALBEDO, vec3(0.125, 0.089, 0.050), dust * 0.42);
		ROUGHNESS = mix(ROUGHNESS, detail.b, rubber);
	} else {
		vec3 weights = pow(n, vec3(6.0));
		weights /= max(dot(weights, vec3(1.0)), 0.001);
		vec3 p = part_position * vec3(4.25, 1.95, 4.25);
		vec3 detail = texture(detail_map, p.zy).rgb * weights.x
			+ texture(detail_map, p.xz + vec2(0.32, 0.47)).rgb * weights.y
			+ texture(detail_map, p.xy + vec2(0.61, 0.14)).rgb * weights.z;
		float abrasion = smoothstep(0.12, 0.76, detail.g);
		float grime = 0.73 + detail.r * 0.41;
		ALBEDO = mix(base * grime, mix(vec3(0.12, 0.117, 0.109), base, 0.42), abrasion * 0.75);
		ROUGHNESS = mix(clamp(ROUGHNESS + 0.21 * detail.b, 0.0, 1.0), 0.29, abrasion * 0.65);
		METALLIC = mix(METALLIC, max(METALLIC, 0.65), abrasion * 0.65);
	}
}
