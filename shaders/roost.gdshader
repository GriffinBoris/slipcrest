shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx;
#include "res://shaders/roost.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying flat vec3 earth;
varying flat vec3 kind; // Metres across a grain, sticky, wet
varying vec2 local;
varying vec3 weather;
varying vec3 normal_at;
varying float clear_view;

void vertex(){
	vec3 face;
	vec4 flight,place;
	vec2 id;
	vec3 p=strip(VERTEX,UV.x,MODEL_MATRIX,COLOR,INSTANCE_CUSTOM,face,flight,place,id);
	flown=flight;
	spot=place;
	patch_id=id;
	vec2 look=ends(INSTANCE_CUSTOM.y);
	earth=unpack(INSTANCE_CUSTOM.z);
	// Flying grains scatter light among each other and look paler than packed ground.
	earth=mix(earth,vec3(dot(earth,vec3(.3,.6,.1))),.14)*1.12;
	kind=vec3(look.x*.02,look.y,ends(INSTANCE_CUSTOM.w).x);
	local=VERTEX.xy;
	weather=open_shade(p);
	vec3 eye=p-CAMERA_POSITION_WORLD;
	// Only an eye that follows the machine looks through its plume at the way ahead.
	float turn=ends(MODEL_MATRIX[3].z).y*TAU;
	vec2 nose=vec2(sin(turn),cos(turn));
	clear_view=smoothstep(.55,.88,dot(nose,normalize(eye.xz+vec2(1e-4))))*(1.-smoothstep(6.5,10.,length(eye)));
	// Slices along the plume are for an eye beside it, the shells for one behind or above.
	vec2 way=vec2(MODEL_MATRIX[0].z,MODEL_MATRIX[2].z)-vec2(MODEL_MATRIX[0].y-MODEL_MATRIX[0].x,MODEL_MATRIX[2].y-MODEL_MATRIX[2].x)/max(.002,ends(MODEL_MATRIX[3].y).x*.1);
	float beside=abs(dot(eye.xz,vec2(way.y,-way.x)))/(length(eye)*length(way)+1e-4);
	flown.x*=id.y<1. ? smoothstep(.12,.45,beside) : 1.-smoothstep(.45,.85,beside);
	VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
	normal_at=mat3(VIEW_MATRIX)*face;
	NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
	if(flown.x<.004 || VERTEX.z>-.5) VERTEX=vec3(0.);
}

float field(vec2 p){return texture(cloud_cells,p).r;}
vec4 chance(vec2 p){
	vec4 q=fract(p.xyxy*vec4(.1031,.1030,.0973,.1099));
	q+=dot(q,q.wzxy+33.33);
	return fract((q.xxyz+q.yzzw)*q.zywx);
}
// Single grains, one in every cell that the density fills. Returns cover and tone.
vec3 grains(vec2 metres,float size,float pixel,float fill){
	vec2 at=metres/size,id=floor(at),f=at-id;
	vec4 h=chance(id);
	float r=.20+.27*h.z;
	vec2 d=(f-mix(vec2(r),vec2(1.-r),h.xy))/r;
	float soft=min(1.,pixel/(size*r));
	return vec3((1.-smoothstep(1.-soft,1.+soft,length(d)))*step(h.w,fill),fract(h.z*7.3+h.x*3.1),d.y);
}

void fragment(){
	float age=flown.w,high=flown.y;
	vec3 n=normalize(normal_at);
	float toward=abs(dot(n,VIEW));
	float pixel=-VERTEX.z*2./(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	// Every lug tears out its own burst. They stand apart near the ground and blur into
	// one cloud as they rise. Fine threads run along the flight inside them.
	// Across the tire no burst is as straight as a bar, and its sides are torn.
	float shell=step(1.,patch_id.y);
	float sway=field(vec2(flown.z*.31+.17,spot.w*.05))-.5;
	float pulse=spot.w+shell*sway*5.;
	float fold=textureLod(cloud_cells,vec2(pulse*.15625,high*.21+flown.z*.09),2.5).r;
	float blur=smoothstep(.35,1.,high)*smoothstep(.1,.7,age);
	float burst=textureLod(cloud_cells,vec2(pulse*.46875+.10*fold,high*.17-flown.z*.12+.31),4.+1.5*blur).r;
	float thread=field(vec2(pulse*.625+high*.35,high*1.9+flown.z*.53+.13*fold));
	float lump=field(vec2(pulse*1.09375-.2*fold,high*4.6+flown.z*1.3));
	float torn=smoothstep(mix(.36,.22,blur),mix(.62,.80,blur),.62*burst+.38*fold);
	float crumbly=smoothstep(.002,.0065,kind.x);
	float body=mix(.26,2.1,torn)*(.45+1.1*thread)*(.55+.9*lump);
	// Slices seen from their edge give way to those that face the eye.
	float tau=11.*flown.x*body*toward*smoothstep(.12,.45,toward);
	tau*=mix(1.,smoothstep(1.,.35,abs(flown.z)+(lump-.5)*1.1+(burst-.5)*.8),shell);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	tau*=clamp((VERTEX.z-behind.z/behind.w)/.10,0.,1.);
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	tau*=1.-.93*clear_view*(1.-smoothstep(.12,.34,length((angle-vec2(0.,.05))*vec2(1.,.85))));
	tau*=smoothstep(.6,mix(2.2,3.8,clear_view),-VERTEX.z);
	// Dense soil hides what is behind it. Where it thins out it falls apart into grains.
	vec2 metres=vec2(spot.x*(local.y-patch_id.x)+spot.y*local.x,spot.z*local.x)+patch_id.yy*vec2(37.,19.);
	float size=max(kind.x*2.,1.35*pixel);
	float fill=1.-exp(-1.5*tau);
	vec3 a=grains(metres,size,pixel,fill);
	vec3 b=grains(metres*vec2(1.,-1.)+7.7,size*1.9,pixel,fill*.42);
	float smooth_part=1.-exp(-max(0.,tau-mix(.16,.03,blur)-.10*crumbly)*1.25);
	// Ground that breaks into crumbs throws some big ones among the small.
	vec3 c=grains(metres.yx+3.1,size*3.6,pixel,fill*.42*crumbly);
	if(c.x>a.x) a=vec3(c.x,c.y*.4,c.z);
	float cover=max(smooth_part,max(a.x,b.x)*(.55+.45*smoothstep(.0,.5,tau)));
	float tone=mix(.5,a.x>.5 ? a.y : b.y,max(a.x,b.x));
	// The sun is filtered on its way down through the plume, so the root stays dark and
	// saturated and the thin top lets it through.
	float deep=exp(-1.05*tau)*mix(.12,1.,smoothstep(.0,.62,high+.45*(lump-.5)));
	vec3 shade=earth*mix(vec3(.33,.30,.275),mix(vec3(1.14,1.12,1.10),vec3(.78),crumbly),deep);
	ALBEDO=shade*(.72+.56*tone)*(.80+.5*lump)*weather;
	ALPHA=cover;
	ROUGHNESS=1.;
	SPECULAR=0.;
	AO=mix(.72,1.,deep);
	BACKLIGHT=vec3(deep);
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	float lit=.34+1.25*through*BACKLIGHT.r;
	// Light that enters beside a shadow scatters into it.
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*(.14+.86*mix(ATTENUATION,sqrt(ATTENUATION),.4));
}
