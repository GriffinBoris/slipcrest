// Clouds baked by tools/cumulus.gd from marched volumes. The plate is centred on
// the bearing of the sun. Red is the light of a high sun, green of a low one,
// blue of the open sky and alpha the coverage, all premultiplied.
uniform sampler2D cumulus : filter_linear_mipmap, repeat_enable;

vec3 cumulus_over(vec3 clear,vec3 dir,float phi,float alt,vec3 sunlight,vec3 skylight){
	if(alt<=.004)return clear;
	float low=clamp((.395-solar.y)/.281,0.,1.);
	// Fix the mip. The bearing wraps behind the rider and a seam would show.
	vec4 cloud=textureLod(cumulus,vec2(.5+(phi-bearing)/TAU,1.-sqrt(max(0.,alt/(.5*PI)))),0.);
	return clear*(1.-cloud.a)+sunlight*mix(cloud.r,cloud.g,low)+skylight*cloud.b;
}
