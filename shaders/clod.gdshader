shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, world_vertex_coords;
#include "res://shaders/clouds.gdshaderinc"
// A lump of soil and its crumbs, solid and lit. UV and UV2.x hold where a crumb sits in
// the handful, which opens as it flies. Custom data: how far it has opened, a chance,
// how sticky the soil is and metres across the lump. Alpha carries how wet it is.
varying vec3 grain_at;
varying vec3 pigment;
varying float gloss;

void vertex(){
	vec3 place=vec3(UV,UV2.x);
	// Turn the handful its own way, so two of them never look alike.
	float a=INSTANCE_CUSTOM.y*TAU,b=INSTANCE_CUSTOM.y*37.;
	place=vec3(place.x*cos(a)-place.z*sin(a),place.y,place.x*sin(a)+place.z*cos(a));
	place=vec3(place.x,place.y*cos(b)-place.z*sin(b),place.y*sin(b)+place.z*cos(b));
	VERTEX+=place*INSTANCE_CUSTOM.x;
	grain_at=VERTEX*430.;
	float wet=COLOR.a;
	// From afar the highlights of wet crumbs would only be bright dots.
	float pixel=distance(VERTEX,CAMERA_POSITION_WORLD)*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	gloss=wet*wet*mix(1.,.08,smoothstep(.0015,.006,pixel));
	float tone=fract(INSTANCE_CUSTOM.y*7.+UV2.y*5.3);
	// Broken faces show the darker, damper inside of the ground.
	pigment=COLOR.rgb*mix(.55,1.15,tone)*mix(1.,.80,wet)*open_shade(VERTEX);
}

void fragment(){
	vec3 pits=sin(grain_at.yzx*1.7+sin(grain_at.zxy*2.3)*1.2);
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*(pits*.22));
	ALBEDO=pigment*(.86+.16*pits.x*pits.y);
	ROUGHNESS=mix(.95,.34,gloss);
	SPECULAR=mix(.12,.5,gloss);
	// Drawn in one pass, without a depth pass before it. Its vertices are the cost.
	ALPHA=1.;
	BACKLIGHT=pigment*.30;
}
