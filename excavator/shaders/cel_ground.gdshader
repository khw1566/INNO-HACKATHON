shader_type spatial;
render_mode cull_disabled;

#include "res://excavator/shaders/cel_light.gdshaderinc"

uniform sampler2D ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float texture_scale = 1.0;
uniform bool use_vertex_color = false;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 position = world_position * texture_scale;
	vec3 weight = abs(world_normal);
	weight /= max(weight.x + weight.y + weight.z, 0.0001);
	vec3 ground = texture(ground_albedo, position.zy).rgb * weight.x
		+ texture(ground_albedo, position.xz).rgb * weight.y
		+ texture(ground_albedo, position.xy).rgb * weight.z;
	ALBEDO = use_vertex_color ? ground * COLOR.rgb : ground;
	ROUGHNESS = 0.94;
}
