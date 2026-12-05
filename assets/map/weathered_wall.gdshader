shader_type spatial;

uniform bool corrugated = false;
varying vec3 map_position;
varying vec3 map_normal;

void vertex() {
	map_position = VERTEX;
	map_normal = NORMAL;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x),
		mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float y = map_position.y;
	float u = abs(map_normal.x) > 0.5 ? map_position.z : map_position.x;
	vec2 p = vec2(u, y);
	float grain = noise(p * 44.0);
	float mottling = noise(p * 1.7);
	float streaks = noise(p * vec2(8.0, 0.65));
	float splash = (1.0 - smoothstep(0.08, 0.88, y + mottling * 0.42)) * streaks;
	vec3 base = COLOR.rgb * (0.85 + mottling * 0.22 + grain * 0.10);
	if (corrugated) {
		float phase = fract(u / 0.155);
		float rib = smoothstep(0.12, 0.43, phase) * (1.0 - smoothstep(0.56, 0.84, phase));
		float visibility = 1.0 - smoothstep(0.022, 0.095, fwidth(u));
		float seam = 1.0 - smoothstep(0.008, 0.036, abs(y - 3.42 + (grain - 0.5) * 0.015));
		float rust = clamp(splash * 1.5 + seam * 0.85 + smoothstep(0.70, 0.90, streaks) * mottling, 0.0, 1.0);
		base *= 0.69 + (rib - 0.5) * 0.39 * visibility;
		base = mix(base, vec3(0.13, 0.060, 0.027), rust * 0.72);
	} else {
		base = mix(base, base * vec3(0.59, 0.65, 0.50), splash * 0.85 + 0.24 * smoothstep(0.58, 0.85, streaks) * mottling);
	}
	ALBEDO = base;
	ROUGHNESS = corrugated ? 0.68 + 0.20 * mottling : 0.94;
}
