#include "res://shaders/coast.gdshaderinc"
#include "res://shaders/storm.gdshaderinc"
// The map stores the height reached by a ray from the ridge above the
// surface, not a black stain on the material. High branches can clear a
// shadow that still covers a fallen block. Sun and fill stay independent.
global uniform sampler2D ridge_atlas : repeat_disable, filter_linear;
global uniform vec2 ridge_sun;
varying float rim_visibility;

float ridge_open(vec3 world, float rise){
	vec2 delta=world.xz-vec2(0.,512.);
	float edge=max(abs(delta.x),abs(delta.y));
	bool coast=world.z< -1536.;
	if((edge>=2038. && !coast) || ridge_sun.y==0.)return 1.;
	vec2 uv=(delta+vec2(2049.,2049.))/vec2(4096.,10240.);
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
float ridge_visibility(vec3 world, float rise){
	return ridge_open(world,rise)*(1.-.94*storm_cast(world));
}

// The part of that bounce which still arrives inside a mountain's shadow. A
// canopy passes on skylight from its upper side, and open sea stays lit.
#ifndef SHADED_GROUND
#define SHADED_GROUND .12
#endif

// Leaves in daylight are a dull, slightly blue green. Pull lime crowns and
// orange bark back to that, and leave straw and dead leaves alone.
vec3 weathered(vec3 c){
	float green=smoothstep(.02,.40,(c.g-c.b)/max(.001,c.g))*(1.-smoothstep(.90,1.12,c.r/max(.001,c.g)));
	float rust=smoothstep(1.35,2.1,c.r/max(.001,c.g));
	float luma=dot(c,vec3(.27,.62,.11));
	c=mix(c,vec3(c.r*.74,c.g*.86,c.b*1.06+.05*luma),green);
	return mix(c,mix(vec3(luma*1.10,luma*.98,luma*.86),c,.52),rust);
}

// Share of the sunlight that a plant's own leaves let through to this point.
#ifndef SUN_GAIN
#define SUN_GAIN 1.
#endif

void light(){
	float gain=LIGHT_IS_DIRECTIONAL?rim_visibility*SUN_GAIN:1.;
	float nl=dot(NORMAL,LIGHT);
	vec3 lamp=LIGHT_COLOR*(gain*ATTENUATION/PI);
#ifdef THIN_LEAVES
	// A leaf transmits diffuse light to the shaded side.
	// Sun caught by the rest of the canopy reaches every leaf as a green fill.
	if(LIGHT_IS_DIRECTIONAL)DIFFUSE_LIGHT+=LIGHT_COLOR*(gain/PI)*vec3(.072,.085,.050);
	// Against the sun it glows, because a leaf spreads little of what it passes.
	float glow=.80+1.5*pow(max(0.,-dot(VIEW,LIGHT)),3.);
	DIFFUSE_LIGHT+=lamp*(max(0.,nl+.20)/1.62+max(0.,-nl)*glow*vec3(.60,.66,.17));
#else
	DIFFUSE_LIGHT+=lamp*max(0.,nl);
#endif
#ifdef THIN_CLOTH
	// Cloth always lies in its own shadow map, so sun that passes through it
	// cannot be tested against that map. The weave spreads it, so a fold that
	// turns edge-on to the sun still glows.
	DIFFUSE_LIGHT+=LIGHT_COLOR*THIN_CLOTH*(gain*(LIGHT_IS_DIRECTIONAL?1.:ATTENUATION)*(.32+.68*max(0.,-nl))/PI);
#endif
#ifdef SUNLIT_GROUND
	// Sand and water around a cliff are in full sun. They light the faces that
	// the sun cannot reach, most of all the undersides. In the shade of a
	// mountain the sand is dark too.
	if(LIGHT_IS_DIRECTIONAL){
		float down=(.5-.5*(mat3(INV_VIEW_MATRIX)*NORMAL).y)*mix(SHADED_GROUND,1.,rim_visibility)*mix(.45,1.,ATTENUATION);
		DIFFUSE_LIGHT+=LIGHT_COLOR*(SUNLIT_GROUND*(down/PI));
	}
#endif
#ifndef CROWN_CARD
	float gloss=pow(max(0.,dot(NORMAL,normalize(LIGHT+VIEW))),mix(32.,7.,ROUGHNESS));
	SPECULAR_LIGHT+=lamp*(.042*gloss*max(0.,nl));
#endif
}
