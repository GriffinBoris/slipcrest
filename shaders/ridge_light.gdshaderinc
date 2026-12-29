#include "res://shaders/coast.gdshaderinc"
// The map stores the height reached by a ray from the ridge above the
// surface, not a black stain on the material. High branches can clear a
// shadow that still covers a fallen block. Sun and fill stay independent.
global uniform sampler2D ridge_atlas : repeat_disable, filter_linear;
global uniform vec2 ridge_sun;
varying float rim_visibility;

float ridge_visibility(vec3 world, float rise){
	vec2 delta=world.xz-vec2(0.,512.);
	float edge=max(abs(delta.x),abs(delta.y));
	bool coast=world.z< -1536.;
	if((edge>=2038. && !coast) || ridge_sun.y==0.)return 1.;
	vec2 uv=(delta+vec2(2049.,6145.))/vec2(4096.,14336.);
	if(coast){
		uv=coast_uv(world.xz);
		edge=mix(1710.,2038.,smoothstep(-1960.,-1536.,world.z));
	}
	vec2 reach=textureLod(ridge_atlas,uv,0.).rg;
	vec2 depth=reach*reach*63.50097656-max(0.,rise);
	vec2 shade=smoothstep(vec2(.075),vec2(1.98),depth);
	float cover=mix(shade.x,shade.y,ridge_sun.x)*(1.-smoothstep(1710.,2038.,edge));
	return 1.-cover*ridge_sun.y;
}

void light(){
	float gain=LIGHT_IS_DIRECTIONAL?rim_visibility:1.;
	float nl=dot(NORMAL,LIGHT);
	vec3 lamp=LIGHT_COLOR*(gain*ATTENUATION/PI);
#ifdef THIN_LEAVES
	// A leaf transmits diffuse light to the shaded side.
	// Sun caught by the rest of the canopy reaches every leaf as a green fill.
	if(LIGHT_IS_DIRECTIONAL)DIFFUSE_LIGHT+=LIGHT_COLOR*(gain/PI)*vec3(.072,.085,.050);
	DIFFUSE_LIGHT+=lamp*(max(0.,nl+.26)/1.76+max(0.,-nl)*vec3(.46,.55,.17));
#else
	DIFFUSE_LIGHT+=lamp*max(0.,nl);
#endif
#ifdef SUNLIT_GROUND
	// Sand and water around a cliff are in full sun. They light the faces that
	// the sun cannot reach, most of all the undersides.
	if(LIGHT_IS_DIRECTIONAL){
		float down=.5-.5*(mat3(INV_VIEW_MATRIX)*NORMAL).y;
		DIFFUSE_LIGHT+=LIGHT_COLOR*(SUNLIT_GROUND*(down/PI));
	}
#endif
#ifndef CROWN_CARD
	float gloss=pow(max(0.,dot(NORMAL,normalize(LIGHT+VIEW))),mix(32.,7.,ROUGHNESS));
	SPECULAR_LIGHT+=lamp*(.042*gloss*max(0.,nl));
#endif
}
