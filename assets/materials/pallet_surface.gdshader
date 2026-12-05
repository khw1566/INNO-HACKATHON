shader_type spatial;

uniform sampler2D wood_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paper_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D canvas_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D rack_steel_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool coat_rack_steel = false;

varying vec3 local_position;
varying vec3 local_normal;

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}

vec3 sample_detail(sampler2D map, vec3 p, vec3 w) {
	return texture(map, p.zy).rgb * w.x
		+ texture(map, p.xz).rgb * w.y
		+ texture(map, p.xy).rgb * w.z;
}

void fragment() {
	vec3 base = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) {
		base = mix(base / 12.92, pow((base + 0.055) / 1.055, vec3(2.4)),
			step(vec3(0.04045), base));
	}
	vec3 weights = pow(abs(normalize(local_normal)), vec3(8.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	ALBEDO = base;
	ROUGHNESS = 0.92;
	// PalletBuilder stores an opaque material selector in the mesh color alpha.
	if (COLOR.a < 0.375) {
		ALBEDO *= sample_detail(wood_map, local_position * vec3(0.78, 2.25, 2.25), weights);
		ROUGHNESS = 0.94;
	} else if (COLOR.a < 0.625) {
		ALBEDO *= sample_detail(paper_map, local_position * 1.25, weights);
		ROUGHNESS = 0.96;
	} else if (COLOR.a < 0.875) {
		vec3 p = local_position * 1.8;
		vec3 wear = texture(wear_map, p.zy).rgb * weights.x
			+ texture(wear_map, p.xz).rgb * weights.y
			+ texture(wear_map, p.xy).rgb * weights.z;
		float scrapes = smoothstep(0.27, 0.72, wear.g);
		ALBEDO = mix(base * (0.82 + 0.22 * wear.r), vec3(0.096, 0.085, 0.064), scrapes * 0.75);
		ROUGHNESS = 0.70 + 0.20 * wear.b;
		METALLIC = scrapes * 0.44;
	} else if (COLOR.a < 0.975) {
		ALBEDO *= sample_detail(canvas_map, local_position * 1.30, weights);
		ROUGHNESS = 0.98;
	} else if (coat_rack_steel) {
		vec3 p = local_position * vec3(2.6, 1.15, 2.6);
		vec3 wear = texture(rack_steel_map, p.zy).rgb * weights.x
			+ texture(rack_steel_map, p.xz).rgb * weights.y
			+ texture(rack_steel_map, p.xy).rgb * weights.z;
		float chips = smoothstep(0.14, 0.64, wear.g);
		float kick_dirt = (1.0 - smoothstep(0.04, 0.58, local_position.y)) * (0.42 + wear.r * 0.43);
		ALBEDO = mix(base * (0.83 + wear.r * 0.24), vec3(0.095, 0.084, 0.060), chips * 0.54);
		ALBEDO *= 1.0 - 0.42 * kick_dirt;
		ROUGHNESS = 0.52 + 0.40 * wear.b;
		METALLIC = chips * 0.35;
	}
}
