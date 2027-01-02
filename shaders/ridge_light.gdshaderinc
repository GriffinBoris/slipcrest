#include "res://shaders/island.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// Models take the shade of the hills from the same skyline as the ground.
varying float rim_visibility;

float ridge_visibility(vec3 world, float rise){
	return skyline_sun(world.xz,rise)*(1.-.94*storm_cast(world));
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
	float open=clamp(rim_visibility,0.,1.),gain=LIGHT_IS_DIRECTIONAL?open*SUN_GAIN:1.;
	float nl=dot(NORMAL,LIGHT);
	vec3 lamp=LIGHT_COLOR*(gain*ATTENUATION/PI);
#ifdef BOUNCED
	lamp/=BOUNCED;
#endif
#ifdef LAID_SOIL
	// Loose ground that lies on a thing is as warm in a raking light as the ground beside it.
	lamp*=mix(vec3(1.),.96*mix(vec3(1.,.902,.815),vec3(1.),smoothstep(.018,.54,nl)),LAID_SOIL);
#endif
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
		float down=(.5-.5*(mat3(INV_VIEW_MATRIX)*NORMAL).y)*mix(SHADED_GROUND,1.,open)*mix(.45,1.,ATTENUATION);
		DIFFUSE_LIGHT+=LIGHT_COLOR*(SUNLIT_GROUND*(down/PI));
	}
#endif
#ifndef CROWN_CARD
	float gloss=pow(max(0.,dot(NORMAL,unit(LIGHT+VIEW,NORMAL))),mix(32.,7.,ROUGHNESS));
	SPECULAR_LIGHT+=lamp*(.042*gloss*max(0.,nl));
#endif
}
