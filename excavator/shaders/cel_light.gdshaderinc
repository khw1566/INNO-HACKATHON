// Three levels of direct sunlight. Ambient light still fills the cast shadows.
void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float diffuse = facing * ATTENUATION;
	if (LIGHT_IS_DIRECTIONAL) {
		diffuse = 0.43 * smoothstep(0.12, 0.16, diffuse)
			+ 0.57 * smoothstep(0.57, 0.62, diffuse);
	}
	vec3 irradiance = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += irradiance * diffuse;

	// Rough steel gets a restrained glint, while smooth chrome gets a bright core.
	float metal = smoothstep(0.18, 0.60, METALLIC);
	if (metal > 0.0) {
		vec3 halfway = normalize(LIGHT + VIEW);
		float alignment = max(dot(NORMAL, halfway), 0.0);
		float edge = mix(0.985, 0.91, ROUGHNESS);
		float shoulder = smoothstep(edge - 0.03, edge - 0.015, alignment);
		float core = smoothstep(edge, edge + 0.015, alignment);
		float glint = (0.20 * shoulder + 0.80 * core) * mix(1.35, 0.48, ROUGHNESS);
		float visibility = smoothstep(0.0, 0.16, facing) * ATTENUATION;
		vec3 tint = mix(vec3(1.0), ALBEDO, 0.22);
		SPECULAR_LIGHT += irradiance * tint * glint * visibility * metal * SPECULAR_AMOUNT;
	}
}
