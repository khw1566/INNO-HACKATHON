shader_type sky;

uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float night_blend : hint_range(0.0, 1.0) = 0.0;

float cloud_density(vec2 uv) {
	return texture(cloud_noise, uv).r * 0.78
		+ texture(cloud_noise, uv * 2.31 + vec2(0.31, 0.73)).r * 0.22;
}

void sky() {
	float height = EYEDIR.y;
	float elevation = max(height, 0.0);
	vec3 horizon = mix(vec3(0.65, 0.58, 0.49), vec3(0.012, 0.020, 0.045), night_blend);
	vec3 zenith = mix(vec3(0.12, 0.25, 0.50), vec3(0.002, 0.004, 0.012), night_blend);
	vec3 ground = mix(vec3(0.20, 0.22, 0.19), vec3(0.003, 0.005, 0.010), night_blend);
	vec3 sky_color = mix(horizon, zenith, pow(elevation, 0.31));
	sky_color = mix(sky_color, ground, smoothstep(0.0, 0.48, -height));

	vec3 sun_direction = vec3(0.0, 1.0, 0.0);
	vec3 sunlight = vec3(0.0);
	if (LIGHT0_ENABLED) {
		sun_direction = LIGHT0_DIRECTION;
		sunlight = LIGHT0_COLOR * LIGHT0_ENERGY * (1.0 - night_blend);
	}
	float alignment = max(dot(EYEDIR, sun_direction), 0.0);
	float solar_disk = smoothstep(0.999976, 0.999991, alignment);
	sky_color += sunlight * (solar_disk * 9.0 + pow(alignment, 280.0) * 0.27
		+ pow(alignment, 18.0) * 0.10);

	// Project onto two cloud layers, fading the lower layer into the horizon haze.
	vec2 plane = EYEDIR.xz / max(elevation, 0.065);
	vec2 upper_uv = plane * vec2(0.041, 0.056) + vec2(0.54, 0.49);
	float wisps = smoothstep(0.54, 0.72, cloud_density(upper_uv))
		* smoothstep(0.015, 0.14, height);
	vec3 thin_cloud = mix(vec3(0.74, 0.77, 0.81), vec3(0.025, 0.034, 0.064), night_blend);
	sky_color = mix(sky_color, thin_cloud, wisps * 0.36);

	vec2 lower_uv = plane * vec2(0.102, 0.16) + vec2(0.32, 0.69);
	float density = cloud_density(lower_uv);
	float coverage = smoothstep(0.45, 0.59, density) * smoothstep(0.02, 0.17, height);
	float sunward_density = cloud_density(lower_uv + sun_direction.xz * 0.025);
	float lit_edge = smoothstep(-0.02, 0.1, density - sunward_density);
	float cloud_light = clamp(0.42 + 0.52 * lit_edge
		- 0.40 * smoothstep(0.52, 0.72, density), 0.0, 1.0);
	vec3 shade = mix(vec3(0.15, 0.20, 0.29), vec3(0.009, 0.014, 0.029), night_blend);
	vec3 highlight = mix(vec3(0.74, 0.76, 0.79), vec3(0.034, 0.045, 0.067), night_blend);
	vec3 cloud_color = mix(shade, highlight, cloud_light);
	cloud_color += sunlight * pow(alignment, 12.0) * (0.035 + lit_edge * 0.46);
	cloud_color = mix(horizon, cloud_color, smoothstep(0.01, 0.22, height));

	COLOR = mix(sky_color, cloud_color, coverage * 0.98);
}
