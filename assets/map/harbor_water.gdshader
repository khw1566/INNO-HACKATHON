shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

varying vec2 harbor_xz;

void vertex() {
	harbor_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float shift = sin(harbor_xz.y * 0.22 + TIME * 0.22) * 1.2
		+ sin(harbor_xz.x * 0.17 - harbor_xz.y * 0.13) * 0.84;
	float a = sin(dot(harbor_xz, vec2(1.53, 0.28)) + shift + TIME * 0.75);
	float b = sin(dot(harbor_xz, vec2(0.79, -0.32)) - shift * 0.51 + TIME * 0.42);
	float crest = smoothstep(0.22, 1.0, a * 0.65 + b * 0.35);
	ALBEDO = mix(vec3(0.042, 0.19, 0.27), vec3(0.12, 0.33, 0.42), crest * 0.32);
	ROUGHNESS = mix(0.36, 0.51, crest);
	SPECULAR = 0.42;
}
