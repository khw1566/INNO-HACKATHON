shader_type spatial;

uniform sampler2D palette_color : source_color, filter_nearest, repeat_disable;
uniform sampler2D palette_finish : filter_nearest, repeat_disable;
uniform sampler2D wear_map : filter_linear_mipmap, repeat_enable;

varying vec3 part_position;
varying vec3 part_normal;

void vertex() {
	part_position = VERTEX;
	part_normal = NORMAL;
}

void fragment() {
	vec3 paint = texture(palette_color, UV).rgb;
	vec3 finish = texture(palette_finish, UV).rgb;
	vec3 weights = pow(abs(normalize(part_normal)), vec3(5.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	vec3 p = part_position * 1.85;
	vec3 wear = texture(wear_map, p.zy).rgb * weights.x
		+ texture(wear_map, p.xz + vec2(0.37, 0.61)).rgb * weights.y
		+ texture(wear_map, p.xy + vec2(0.19, 0.26)).rgb * weights.z;

	// Warm enamel shares the palette with rubber, polymer and machined fittings.
	float enamel = smoothstep(0.17, 0.45, paint.r)
		* smoothstep(0.06, 0.32, paint.r - paint.b)
		* smoothstep(0.08, 0.25, paint.g);
	float chips = smoothstep(0.29, 0.70, wear.g)
		* mix(0.58, 1.0, smoothstep(0.29, 0.49, wear.r)) * enamel;
	vec3 weathered = paint * (0.68 + 0.44 * wear.r);
	ALBEDO = mix(paint, weathered, enamel);
	ALBEDO = mix(ALBEDO, vec3(0.126, 0.098, 0.064), chips * 0.80);
	ROUGHNESS = mix(finish.g, max(finish.g, 0.38 + wear.b * 0.42), enamel);
	METALLIC = mix(finish.b, 0.58, chips);
}
