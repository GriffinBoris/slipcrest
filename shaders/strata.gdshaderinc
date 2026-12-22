// Same resources on every viewport, including mesa and loose stone meshes.
// RGB reflectance (encoded), roughness / signed XZ, height, ambient visibility.
// See tools/ground-pack.cpp for the normal orientation and per-scan midpoints.
uniform sampler2DArray aggregate_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2DArray relief_map : repeat_enable, filter_linear_mipmap_anisotropic;

#include "res://shaders/soil_layers.gdshaderinc"

// Colour variation around the average reflectance of each source. The scene
// supplies mineral colour, so there is no baked blue sky or directional light.
vec3 strata_tint(vec3 tex, float layer){
	vec3 mean=vec3(.574,.514,.409);
	if(layer==CLAY)mean=vec3(.493,.327,.209);
	if(layer==CRUST)mean=vec3(.813,.662,.507);
	if(layer==SCREE)mean=vec3(.300,.243,.196);
	if(layer==CLIFF)mean=vec3(.513,.412,.315);
	vec3 rel=tex/mean;
	// Retain the different hues of individual stones while keeping dark
	// volcanic grains and sunlit quartz inside a usable reflectance range.
	vec3 hue=mix(rel,vec3(dot(rel,vec3(.27,.61,.12))),.36);
	return clamp(hue*hue,vec3(.13),vec3(2.85));
}
