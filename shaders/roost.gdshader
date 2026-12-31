shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx;
#include "res://shaders/roost.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying flat vec3 earth;
varying flat vec3 kind; // Metres across a grain, sticky, wet
varying vec2 local;
varying vec3 weather;
varying vec3 normal_at;
varying vec2 relief; // How far solid pieces are lit by their own shape, and how glossy they are
varying vec3 regard; // How far the eye looks along the plume at the way ahead, and from beside it, then metres over the tire's root

void vertex(){
	bool curtain=VERTEX.z>1.5;
	float share=curtain && INSTANCE_CUSTOM.w>0. ? 0. : wanted(middle-CAMERA_POSITION_WORLD,curtain);
	if(share<.01) VERTEX=vec3(0.);
	else{
		vec3 face;
		vec4 flight,place;
		vec2 id;
		vec3 p=strip(VERTEX,UV.x*share,MODEL_MATRIX,COLOR,INSTANCE_CUSTOM,face,flight,place,id);
		flown=flight;
		spot=place;
		patch_id=id;
		vec2 look=ends(INSTANCE_CUSTOM.y);
		earth=unpack(INSTANCE_CUSTOM.z);
		// Flying grains scatter light among each other and look paler than packed ground.
		earth=mix(earth,vec3(dot(earth,vec3(.3,.6,.1))),.06)*1.04;
		kind=vec3(look.x*.02,look.y,ends(abs(INSTANCE_CUSTOM.w)).x);
		// Water darkens soil.
		earth*=mix(1.,.66,smoothstep(.08,.6,kind.z));
		local=VERTEX.xy;
		weather=open_shade(p);
		vec3 eye=p-CAMERA_POSITION_WORLD;
		// Only an eye that follows the machine looks through its plume at the way ahead.
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,behind=dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4)));
		regard=vec3(smoothstep(.55,.88,behind)*(1.-smoothstep(6.5,10.,length(eye))),smoothstep(.85,.5,abs(behind)),p.y-middle.y+.6);
		VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
		normal_at=mat3(VIEW_MATRIX)*face;
		NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
		if(flown.x<.004 || VERTEX.z>-.5) VERTEX=vec3(0.);
	}
}

float field(vec2 p){return texture(cloud_cells,p).r;}
float chance(vec2 p){
	vec3 q=fract(p.xyx*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
// The sheet draws out as it flies, but what is in it keeps its size. So the pattern goes
// over to twice as many waves each time the sheet has grown to twice its length.
float drawn(float x,float y,float level){
	float m=exp2(floor(level));
	return mix(field(vec2(x*m,y)),field(vec2(x*m*2.+.37,y)),smoothstep(.3,.7,fract(level)));
}
// How much soil holds together at a point, about .47 in the middle. Cut off at a limit it
// gives pieces of every size: ragged crumbs, or for mud torn sheets that pull strings.
float crumbs(float x,float y,float level){
	return .60*drawn(x*2.9,y*3.828125,level)+.40*drawn(x*1.1+.2,y*1.359375,level);
}
float shreds(float x,float y,float level){
	float warp=field(vec2(x*.5,y*.25))-.5;
	float sheet=field(vec2(x*.55+.1*warp,y*.546875+.22*warp));
	float ridge=1.-7.*abs(field(vec2(x*.9+.31,y*1.59375+.5*warp))-.5);
	return .55*sheet+.18*clamp(ridge,-.5,1.)+.33*drawn(x*2.2+.2,y*1.796875,level);
}

void fragment(){
	float age=flown.w,high=flown.y;
	vec3 n=normalize(normal_at);
	float toward=abs(dot(n,VIEW));
	// Too thin to see, so spare the reads.
	if(flown.x*toward<.0004) discard;
	float pixel=-VERTEX.z*2./(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	// Every lug tears out its own burst. They stand apart near the ground and blur into
	// one cloud as they rise. Fine threads run along the flight inside them.
	float curtain=step(1.,patch_id.y),pulse=spot.w;
	float fold=textureLod(cloud_cells,vec2(pulse*.15625,high*.21+flown.z*.09),2.5).r;
	float blur=smoothstep(.35,1.,high)*smoothstep(.1,.7,age);
	float burst=textureLod(cloud_cells,vec2(pulse*.46875+.10*fold,high*.17-flown.z*.12+.31),4.+1.5*blur).r;
	float thread=field(vec2(pulse*.625+high*.35,high*1.9+flown.z*.53+.13*fold));
	float lump=field(vec2(pulse*1.09375-.2*fold,high*4.6+flown.z*1.3));
	float torn=smoothstep(mix(.36,.22,blur),mix(.62,.80,blur),.62*burst+.38*fold);
	float crumbly=smoothstep(.002,.0065,kind.x);
	float body=mix(.26+.3*crumbly,2.1-.4*crumbly,torn)*(.45+1.1*thread)*(.55+.9*lump);
	// Slices seen from their edge give way to those that face the eye.
	float tau=11.*flown.x*body*toward*smoothstep(.12,.45,toward);
	// A curtain is torn at its sides and its top, or a row of them would look like stairs.
	float rim=length(vec2(flown.z,max(0.,high-.2)/.8))+(lump-.5)*.5+(burst-.5)*.7+(thread-.5)*.4;
	// Thick soil would still be solid close to its rim, so it is thinned before the tear.
	// Crumbs and mud hide more than sand that has spread as far.
	float dense=1.5+1.3*crumbly;
	tau=mix(tau,dense*tau/(1.+.45*tau)*smoothstep(1.02+.25*crumbly,.12+.2*crumbly,rim)*smoothstep(-.02,.16,high)*smoothstep(1.,.62,max(high,abs(flown.z))+.35*(lump-.5)),curtain);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	tau*=clamp((VERTEX.z-behind.z/behind.w)/mix(.10,.45,curtain),0.,1.);
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	// Only what stands before the way ahead has to give way, not the root below it.
	tau*=1.-.86*regard.x*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)));
	tau*=smoothstep(.6,mix(2.2,3.2,regard.x),-VERTEX.z);
	vec2 metres=vec2(spot.x*(local.y-patch_id.x)+spot.y*local.x,spot.z*local.x)+patch_id.yy*vec2(37.,19.);
	float size=max(kind.x*2.,1.35*pixel);
	// Fine soil is one body, and its grain only makes it a little thicker here and thinner
	// there. So where it thins out it fades evenly and leaves no bright dots.
	float grain=chance(floor(metres/size));
	float cover=1.-exp(-1.2*max(0.,tau-.015)*mix(1.,2.*grain,.6));
	float tone=mix(.5,grain,.35);
	float fill=1.-exp(-1.5*tau);
	// Close by from beside single grains show.
	cover=max(cover,.6*regard.y*(1.-crumbly)*step(1.-fill,grain));
	float goo=smoothstep(.12,.6,kind.y),solid=max(goo,crumbly),skin=0.;
	// Farther away more of the pieces are smaller than a pixel and make a body between the
	// large ones, or only scattered dots would be left of it.
	solid*=1.-.6*smoothstep(.004,.012,pixel)-.4*smoothstep(.012,.03,pixel);
	if(solid>.01){
		float x=high*2.4+.13*flown.z,y=pulse+.6*flown.z,level=log2(clamp(spot.x/2.4,.06,2.)),over=0.;
		if(goo<1.) over+=(1.-goo)*crumbs(x,y,level);
		if(goo>0.) over+=goo*shreds(x,y,level);
		// Dense soil has no gaps, but its lumps still show.
		skin=smoothstep(.24,.68,over);
		over-=mix(.72,.29,fill)+.35*smoothstep(.07,.0,fill);
		skin*=mix(1.,1.-exp(-16.*max(over,0.)),.7*solid);
		float edge=max(fwidth(over),.004);
		cover=mix(cover,smoothstep(-edge,edge,over),solid);
		tone=mix(tone,.12+.95*skin,solid);
	}
	// The sun is filtered on its way down through the plume, so the root stays dark and
	// saturated and the thin top lets it through.
	float deep=exp(-1.05*tau*(1.-.6*goo))*mix(.12,1.,smoothstep(.0,.62,high+.45*(lump-.5)));
	// Behind the front curtain stand all the others, and little light comes back from there.
	deep*=mix(1.,mix(.22,1.,smoothstep(.0,1.15,regard.z+.5*(lump-.5))),curtain*smoothstep(.55,.15,age));
	vec3 shade=earth*mix(vec3(.33,.30,.275),mix(vec3(1.04,1.02,1.),vec3(.78),crumbly),deep);
	ALBEDO=shade*(.72+.56*tone)*(.80+.5*lump)*weather;
	ALPHA=cover;
	ROUGHNESS=1.;
	SPECULAR=0.;
	relief=vec2(0.);
	if(solid>.01){
		// A piece bulges about a centimetre. Far away that is less than a pixel.
		vec2 bulge=vec2(dFdx(skin),dFdy(skin))*(.011*smoothstep(.020,.004,pixel)/pixel);
		bulge/=1.+.75*length(bulge);
		NORMAL=normalize(mix(NORMAL,vec3(-bulge,1.),.8*solid));
		relief=vec2(solid,goo*solid*skin*smoothstep(.013,.005,pixel));
		ROUGHNESS=mix(1.,.38,relief.y);
		SPECULAR=.5*relief.y;
	}
	AO=mix(.72,1.,deep);
	BACKLIGHT=vec3(deep);
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	float lit=.32+1.*through*BACKLIGHT.r;
	float shine=pow(max(0.,dot(NORMAL,normalize(VIEW+LIGHT))),60.);
	SPECULAR_LIGHT+=LIGHT_COLOR*(ATTENUATION*relief.y*.45*shine);
	lit=mix(lit,.18+.80*max(0.,dot(NORMAL,LIGHT)),relief.x);
	// Sunlight that enters beside a shadow scatters into it. A lamp must not do that, or
	// it would light soil outside its beam.
	float reach=LIGHT_IS_DIRECTIONAL ? .14+.86*mix(ATTENUATION,sqrt(ATTENUATION),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*reach;
}
