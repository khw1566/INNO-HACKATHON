shader_type spatial;

varying vec3 map_position;
varying float surface_up;

void vertex() {
	map_position = VERTEX;
	surface_up = NORMAL.y;
}

vec2 jitter(vec2 cell) {
	return fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(jitter(cell).x, jitter(cell + vec2(1, 0)).x, f.x),
		mix(jitter(cell + vec2(0, 1)).x, jitter(cell + vec2(1, 1)).x, f.x), f.y);
}

float crack_distance(vec2 p) {
	vec2 cell = floor(p);
	vec2 local = fract(p);
	vec2 nearest = vec2(8.0);
	float first = 100.0;
	float second = 100.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offset = vec2(float(x), float(y));
			vec2 delta = offset + mix(vec2(0.22), vec2(0.78), jitter(cell + offset)) - local;
			float dist = dot(delta, delta);
			if (dist < first) {
				second = first;
				first = dist;
				nearest = delta;
			} else {
				second = min(second, dist);
			}
		}
	}
	return (second - first) / max(0.25, length(nearest));
}

void fragment() {
	vec2 p = map_position.xz;
	float pixel = max(length(dFdx(p)), length(dFdy(p)));
	float broad = noise(p * 0.22);
	float stains = noise(p * 1.15);
	float grit = (noise(p * 96.0) - 0.5) * (1.0 - smoothstep(0.003, 0.026, pixel));
	float shade = 0.79 + 0.27 * broad + 0.20 * stains + 0.42 * grit;
	vec3 base = COLOR.rgb;

	// Green verge, retaining wall and paving share the ground mesh.
	bool paving = surface_up > 0.5 && !(base.g > base.r && base.g > base.b);
	if (paving) {
		vec2 warp = vec2(noise(p * 3.1), noise(p.yx * 4.0)) - 0.5;
		float edge = crack_distance(p * 0.48 + warp * 0.15);
		float width = max(0.007, pixel * 0.52);
		float crack = (1.0 - smoothstep(0.006, 0.012 + width, edge))
			* smoothstep(0.46, 0.70, noise(p * 0.36));
		float grime = smoothstep(0.57, 0.83, broad + 0.22 * stains);
		float bay_x = min(abs(p.x - 22.0 - pow(max(0.0, p.y - 13.0), 2.0) * 0.042),
			abs(p.x - 40.0 + pow(max(0.0, p.y - 13.0), 2.0) * 0.035));
		float tracks = (1.0 - smoothstep(0.07, 0.24, abs(bay_x - 0.62)))
			* smoothstep(10.0, 13.0, p.y) * (1.0 - smoothstep(17.0, 20.0, p.y));
		base *= vec3(0.35, 0.37, 0.39);
		if (map_position.y < -0.50 && map_position.x < -14.0) {
			base *= 0.76;
		}
		base = mix(base, base * vec3(0.75, 0.65, 0.52), grime * 0.55);
		shade *= 1.0 - crack * 0.63 - tracks * (0.16 + stains * 0.20);
	}
	ALBEDO = base * shade;
	ROUGHNESS = 0.90 + broad * 0.08;
	SPECULAR = 0.18;
}
