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
instance uniform float within=1.;
varying vec3 wp;
varying float over;
varying vec4 paint;
varying vec3 cloudy;

void vertex(){
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	free=smoothstep(.3,5.,UV.x);
	over=max(0.,wp.y-base(wp.xz));
	paint=vec4(linear_light(COLOR.rgb),COLOR.a);
	cloudy=under_clouds(wp);
	// Beyond the sun's shadow map a face that sees little sky gets no sun.
	float far=smoothstep(48.,97.,distance(wp,CAMERA_POSITION_WORLD))*free;
	rim_visibility=ridge_visibility(wp,over)*mix(1.,smoothstep(.10,.55,COLOR.a),far);
}

void fragment(){
	vec2 p=wp.xz,q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	vec3 px=dFdx(wp),py=dFdy(wp);
	vec3 up=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	float footprint=max(length(px),length(py)),texel=mix(sqrt(length(cross(px,py))),footprint,.42);
	// From here to the end as the ground does it.
	vec2 stone=vec2(.78*q.x+.626*q.y,.78*q.y-.626*q.x);
	float wash=bed_noise(stone*.0021);
	vec2 wander=vec2(wash-.5,bed_noise(q*.0031)-.5);
	float iron=bed_noise(q*.0077+wander*1.7);
	float mantle=bed_noise((stone+wander*62.)*.018+iron*1.55);
	float mineral=bed_noise(stone*.052+vec2(mantle,iron)*2.36);
	float fleck=bed_noise(p*.814+vec2(mantle,mineral)*3.3);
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
		float level=wp.y+.02*p.x-.012*p.y+2.1*mantle+.51*mineral;
		float bed=noise(vec2(.004*(p.x+p.y),.147*level));
		float shale=noise(vec2(.19*(p.x+.85*p.y),2.1*level)+.6*bed);
		vec3 stripe=mix(vec3(.62,.44,.34),vec3(1.32,1.30,1.24),smoothstep(.30,.66,bed));
		stripe*=.80+.40*mix(.5,shale,1.-smoothstep(.1,.5,texel));
		vec3 slab=vec3(0.);
		float dark=0.;
		if(dist<220.){
			float seen=1.-smoothstep(90.,220.,dist);
			Outcrop face=cliff_surface(wp,up,px,py,mantle,mineral,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
			stripe*=mix(vec3(1.),face.tint,seen);
			slab=face.slope*seen;
			dark=face.occlusion*seen;
		}
		Beds beds=canyon_beds(wp,level,up,mix(texel,footprint,.5),px,py);
		stripe*=(1.+.72*beds.tone)*(1.-.55*beds.shade);
		tint=mix(tint,stripe,wall);
		slope=mix(slope,slab+beds.slope,wall);
		shaded=mix(shaded,max(dark,beds.shade),wall);
	}
	// Water runs down from the crown and leaves dark varnish on the flanks.
	float run=bed_noise(vec2(dot(p,vec2(.71,.70))*.9,wp.y*.05+9.));
	tint*=1.-.42*free*wall*smoothstep(.55,.80,run)*smoothstep(-.35,.1,up.y);
	ALBEDO=paint.rgb*tint*cloudy;
	NORMAL=normalize(mat3(VIEW_MATRIX)*normalize(up+slope));
	ROUGHNESS=.88;
	SPECULAR=.228;
	float open=mix(textureLod(island_grade,fine_uv(p),0.).a*.8+.2,paint.a,free);
	AO=clamp(open*(1.-.74*shaded),.043,1.);
}
