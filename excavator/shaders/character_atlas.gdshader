shader_type spatial;
// Meshy character atlases pack UV islands only a few texels apart. Past mip 1 neighbouring
// islands blend into each other and every UV seam shows as a light or dark line at distance.
// The LOD is clamped so seams stay clean; 2x MSAA and the small on-screen size hide the
// remaining minification shimmer.
render_mode cull_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform float max_lod = 2.0;
uniform float roughness_value = 0.9;

#include "res://excavator/shaders/cel_light.gdshaderinc"

void fragment() {
	float lod = min(textureQueryLod(albedo_texture, UV).y, max_lod);
	ALBEDO = textureLod(albedo_texture, UV, lod).rgb;
	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
	SPECULAR = 0.35;
}
