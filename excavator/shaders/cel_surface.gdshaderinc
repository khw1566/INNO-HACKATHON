#include "res://excavator/shaders/cel_light.gdshaderinc"

uniform vec4 base_color : source_color = vec4(1.0);
uniform float surface_roughness : hint_range(0.0, 1.0) = 0.84;
uniform float surface_metallic : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = base_color.rgb;
	ROUGHNESS = surface_roughness;
	METALLIC = surface_metallic;
}
