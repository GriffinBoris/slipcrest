shader_type spatial;
// Sandstone that grew out of a canyon wall. It is painted by the same functions as
// the walls in ground.gdshader, in the coordinates of the world, so beds, stains and
// colour run through from one into the other. UV.x is the way to that wall in metres
// and the vertex colour is the survey's colour of the wall. See tools/landmarks/arch.py.
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/slickrock.gdshaderinc"
varying float free;
#define SUNLIT_GROUND (free*vec3(.40,.31,.23))
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
varying vec3 wp;
varying float over;
varying vec4 paint;
varying vec3 cloudy;
varying float rained;

void vertex(){
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	free=smoothstep(.3,5.,UV.x);
	over=max(0.,wp.y-base(wp.xz));
	paint=vec4(linear_light(COLOR.rgb),COLOR.a);
	cloudy=under_clouds(wp);
	rained=drenched(wp.xz,180.);
	// Beyond the sun's shadow map a face that sees little sky gets no sun.
	float far=smoothstep(48.,97.,distance(wp,CAMERA_POSITION_WORLD))*free;
	rim_visibility=ridge_visibility(wp,over)*mix(1.,smoothstep(.10,.55,COLOR.a),far);
}

void fragment(){
	vec2 p=wp.xz,q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	vec3 px=dFdx(wp),py=dFdy(wp);
	vec3 up=unit(mat3(INV_VIEW_MATRIX)*NORMAL,vec3(0.,1.,0.));
	float footprint=max(length(px),length(py)),texel=mix(sqrt(length(cross(px,py))),footprint,.42);
	// From here to the end as the ground does it.
	Deposits d=deposits(p,q);
	float mantle=d.mantle,mineral=d.mineral,fleck=d.fleck;
	float steep=length(up.xz)/max(.05,abs(up.y));
	float wall=smoothstep(.38,.70,steep+.2*(fleck-.5));
	vec3 tint=vec3(1.),slope=vec3(0.);
	float shaded=0.;
	if(wall<.99){
		Slickrock deck=slickrock(wp,up,px,py);
		tint=deck.colour/vec3(.520,.262,.150);
		slope=deck.slope;
		shaded=deck.shade;
	}
	if(wall>.01){
		Slickrock face=sandstone_wall(wp,up,px,py,texel,footprint,mantle,mineral);
		tint=mix(tint,face.colour,wall);
		slope=mix(slope,face.slope,wall);
		shaded=mix(shaded,face.shade,wall);
	}
	// Water runs down from the crown and leaves dark varnish on the flanks.
	float run=bed_noise(vec2(dot(p,vec2(.71,.70))*.9,wp.y*.05+9.));
	tint*=1.-.42*free*wall*smoothstep(.55,.80,run)*smoothstep(-.35,.1,up.y);
	ALBEDO=bounded(paint.rgb*tint*cloudy);
	NORMAL=mat3(VIEW_MATRIX)*unit(up+slope,up);
	ROUGHNESS=.88;
	SPECULAR=.228;
	DRENCH(rained*clamp(.6+.5*up.y,0.,1.),.6,.6)
	float open=mix(textureLod(island_grade,fine_uv(p),0.).a*.8+.2,paint.a,free);
	AO=clamp(open*(1.-.74*shaded),.043,1.);
}
