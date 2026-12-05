shader_type spatial;

uniform sampler2D wear_map : filter_linear_mipmap, repeat_enable;

varying vec3 part_position;
varying vec3 part_normal;

void vertex() {
	part_position = VERTEX;
	part_normal = NORMAL;
}

void fragment() {
	vec3 weights = pow(abs(normalize(part_normal)), vec3(5.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	vec3 p = part_position * 1.8;
	vec3 wear = texture(wear_map, p.zy).rgb * weights.x
		+ texture(wear_map, p.xz + vec2(0.27, 0.43)).rgb * weights.y
		+ texture(wear_map, p.xy + vec2(0.33, 0.53)).rgb * weights.z;
	vec3 base = COLOR.rgb;
	float surface_amount = 0.63 * smoothstep(0.027, 0.18, max(base.r, max(base.g, base.b)));
	float scrapes = smoothstep(0.27, 0.72, wear.g) * surface_amount;
	float grime = mix(1.0, 0.77 + 0.28 * wear.r, surface_amount);
	ALBEDO = mix(base * grime, vec3(0.096, 0.085, 0.064), scrapes * 0.75);
	ROUGHNESS = 0.70 + 0.20 * wear.b;
	METALLIC = scrapes * 0.44;
}
