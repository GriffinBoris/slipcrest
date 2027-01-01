shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled;
// A river that runs over an edge. It comes as clear water, turns white where it speeds up,
// tears into strands and ends as a curtain of falling scraps. The mesh stands still and the
// pattern goes through it: each piece keeps the look it had when it left the edge, and what
// is drawn out goes over to finer waves instead of getting longer. The path and the pace
// are those of Cataract.cs. UV is the way aside in metres and the seconds since the edge,
// negative before it, UV2 which of the sheets this is and how close it is to the rim.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
uniform float clock; // Starts again every 1024 seconds
uniform float falls; // How long the water is in the air
uniform float pace; // Metres a second at the edge
uniform float body; // How much there is of it: 1 for a river, less for a veil
varying vec3 light_at;
varying vec3 aside; // Across the water, seen from the eye
varying vec3 along;

void vertex(){
	vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float t=max(0.,UV.y),layer=UV2.x;
	// The sheets swing a little to and fro, each its own way and more the longer they fall.
	float left=clock-UV.y;
	float swing=textureLod(cloud_cells,vec2(left*.125+.31*layer,UV.x*.06+.2*layer),1.).r-.47;
	VERTEX+=NORMAL*swing*min(1.6,1.9*t)*(.5+.5*body);
	light_at=open_shade(p);
	aside=mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*TANGENT;
	along=mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*BINORMAL;
}

// How much water passes here: broad bodies, the strands in them and scraps in the strands.
float water(float left,float x,float level,float worn,float layer){
	float bulk=drawn(left*.125+.37*layer,x*.17+.41*layer,.6*level);
	float strand=drawn(left*.25+.13*layer,x*.61+.16*bulk+.29*layer,.6*level),scrap=drawn(left*1.5+.7*layer,x*1.3+.17*layer,.9*level);
	return mix(.45*bulk+.40*strand+.15*scrap,.30*bulk+.45*strand+.25*scrap,worn);
}
void fragment(){
	float t=UV.y,down=max(0.,t),left=clock-t,x=UV.x,layer=UV2.x;
	float dist=length(VERTEX);
	// Drawn out against the edge, in doublings.
	float speed=sqrt(max(0.,pace*pace+96.2*down*down)),level=log2(max(1e-6,speed/pace*max(.6,pace/4.2)));
	float worn=smoothstep(.15,1.2,down);
	float here=water(left,x,level,worn,layer);
	// The same a little farther up and to the side, for the light.
	float step_=mix(.05,.12,worn);
	float above=water(left+step_/speed*2.,x,level,worn,layer),beside=water(left,x+step_,level,worn,layer);
	// It whitens over the last metres before the edge, first where it runs fastest.
	float quick=smoothstep(-2.4,.25,t),white=clamp(.75*quick*smoothstep(.40,.62,here+.18*quick)+smoothstep(.05,.55,down)*smoothstep(.30,.5,here+.25*down),0.,1.);
	// At its rims it is torn early, in the middle late.
	float rim=UV2.y,torn=mix(-.35,.43+.05*layer/3.,smoothstep(-.1,.85,down))+.24*smoothstep(.35,1.,rim)*smoothstep(-2.,.5,t)+.09*(1.-body)*smoothstep(0.,.8,down);
	float edge=max(fwidth(here),.012)+.06*worn;
	float cover=smoothstep(torn-edge,torn+edge,here);
	// Near the foot it is hardly more than spray.
	cover*=mix(1.,.6,smoothstep(.45*falls,falls,down));
	// Where little hangs together one looks through it.
	float thick=smoothstep(torn-.02,torn+.24,here);
	float clear=(1.-white)*(1.-smoothstep(0.,.5,down));
	vec3 n=unit(NORMAL,VIEW);
	if(dot(n,VIEW)<0.)n=-n;
	n=unit(n-unit(aside,vec3(0.))*clamp((beside-here)/step_,-3.,3.)*mix(.10,.42,worn)-unit(along,vec3(0.))*clamp((here-above)/step_,-3.,3.)*mix(.05,.30,worn),n);
	// Every scrap has a head that is bright and a tail that thins out behind it.
	float tone=clamp(.94+3.4*(here-above)+1.2*(here-.5),.4,1.25);
	vec3 foam=mix(vec3(.36,.42,.46),vec3(.63,.68,.72),mix(1.,thick,worn))*tone,deep=vec3(.055,.085,.078);
	float shown=mix(.62,mix(.95,.35+.55*thick,worn),white)*cover;
	shown*=smoothstep(-19./pace,-12./pace,t)*smoothstep(falls,falls-.12,t);
	// Whoever stands in it looks through it.
	shown*=smoothstep(.4,2.6,dist);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	shown*=clamp((VERTEX.z-ground.z/ground.w)/.18,0.,1.);
	if(shown<.01)discard;
	ALBEDO=bounded(mix(deep,foam,max(white,1.-clear))*light_at);
	NORMAL=n;
	ROUGHNESS=mix(.12,1.,max(white,1.-clear));
	SPECULAR=mix(.5,.1,white);
	BACKLIGHT=vec3(.35*white);
	ALPHA=clamp(shown,0.,1.);
}
