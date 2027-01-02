shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled;
// The muddy water that comes over the rims of the canyons. It runs by the rain that fell on its
// place lately, tears into strands as it falls, and dries up within two minutes after the last
// drop. UV is the way aside, from -1 to 1, and the seconds since it came to the edge, UV2 which of the
// falls this is and how near its end, COLOR.r its speed in 32 metres a second. See RimFalls.cs and, for the big one, cataract.gdshader.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/showers.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
global uniform vec2 breeze;
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
varying vec3 light_at;
varying flat float seed;
varying float runs;

void vertex(){
	vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	seed=UV2.x;
	runs=smoothstep(.12,1.,showers_kept(p.xz,80.));
	float left=breeze.x/TAU*720.-UV.y;
	VERTEX+=NORMAL*(textureLod(cloud_cells,vec2(left*.125+.31*seed,.2*seed),1.).r-.47)*min(.8,.35*UV.y);
	light_at=open_shade(p);
	// It lies on a wall that is drawn a little rougher or smoother at every distance, so bring it closer to the eye.
	vec3 to=CAMERA_POSITION_WORLD-p;
	VERTEX+=to*min(.3,(1.+.004*length(to))/max(.1,length(to)));
	if(runs<=0.)VERTEX=vec3(0.,-4096.,0.);
}

float water(float left,float x,float level){
	return .38*drawn(left*.25+.37*seed,x*.19+.41*seed,level)+.50*drawn(left*.5+.13*seed,x*.55+.29*seed,level)+.12*drawn(left*1.5+.7*seed,x*.9+.17*seed,level);
}

void fragment(){
	float left=breeze.x/TAU*720.-UV.y,level=log2(max(.35,COLOR.r*6.)),here=water(left,UV.x,level),above=water(left+.03,UV.x,level);
	float rim=abs(UV.x),torn=mix(.62,.42,runs)+.20*rim*rim;
	float edge=max(fwidth(here),.02)+.05,cover=smoothstep(torn-edge,torn+edge,here)*(1.-smoothstep(.75,1.,rim));
	cover*=smoothstep(0.,.35,UV.y)*(1.-smoothstep(.86,1.,UV2.y));
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	cover*=clamp((VERTEX.z-ground.z/ground.w)/.08+.5,0.,1.)*smoothstep(.4,2.,length(VERTEX));
	if(cover<.01)discard;
	float foam=clamp(.5+4.*(here-above)+1.3*(here-torn),0.,1.);
	ALBEDO=mix(vec3(.26,.14,.080),vec3(.72,.50,.36),foam)*light_at;
	ALPHA=.9*cover;
	NORMAL=unit(NORMAL,VIEW);
	if(dot(NORMAL,VIEW)<0.)NORMAL=-NORMAL;
	ROUGHNESS=mix(.25,.9,foam);
	SPECULAR=.4;
	BACKLIGHT=vec3(.22,.15,.11);
}
