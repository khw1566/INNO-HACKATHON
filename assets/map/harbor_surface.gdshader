shader_type spatial;

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float meters_per_tile = 3.0;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.4;
uniform float surface_roughness : hint_range(0.0, 1.0) = 0.83;
varying vec3 local_position;
varying vec3 local_normal;

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	vec3 p = local_position / meters_per_tile;
	vec3 w = pow(abs(normalize(local_normal)), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	float detail = texture(detail_albedo, p.zy).r * w.x
		+ texture(detail_albedo, p.xz).r * w.y
		+ texture(detail_albedo, p.xy).r * w.z;
	vec3 paint = mix(COLOR.rgb / 12.92, pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)),
		step(vec3(0.04045), COLOR.rgb));
	ALBEDO = paint * mix(1.0, detail, detail_strength);
	ROUGHNESS = clamp(surface_roughness + (0.9 - detail) * 0.18, 0.0, 1.0);
}
