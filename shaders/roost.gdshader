shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx;
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying flat vec3 earth;
varying flat vec4 kind; // Metres across a grain, sticky, wet and hard
varying vec2 local;
varying vec3 weather;
varying vec3 normal_at;
varying float folded; // The share that a slice keeps where strips lie on top of each other
varying float falls; // From 0 while it still rises to 1 where it comes down as fast as it left
varying float brink; // Near zero where the paths of the grains touch and the plume has its outline, turned over beyond
varying float relief; // How far solid pieces are lit by their own shape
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
		vec4 look=quarters(INSTANCE_CUSTOM.y);
		earth=unpack(INSTANCE_CUSTOM.z);
		// Flying grains scatter light among each other and look paler than packed ground.
		earth=mix(earth,vec3(dot(earth,vec3(.3,.6,.1))),.06)*1.04;
		// Soaked soil is at one half, clear water at 1.
		kind=vec4(look.x*.02,look.y,min(2.*coating(INSTANCE_CUSTOM.w).x,1.),look.w);
		// Water darkens soil.
		earth*=mix(1.,mix(.66,.80,smoothstep(.12,.6,kind.y)),smoothstep(.08,.6,kind.z));
		local=VERTEX.xy;
		weather=open_shade(p);
		vec3 eye=p-CAMERA_POSITION_WORLD;
		// Only an eye that follows the machine looks through its plume at the way ahead.
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,behind=dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4)));
		regard=vec3(smoothstep(.55,.88,behind)*(1.-smoothstep(6.5,10.,length(eye))),smoothstep(.85,.5,abs(behind)),p.y-middle.y+.6);
		VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
		folded=length(face);
		vec3 kick=vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z);
		float drag=slowed(kick,flown.y,smoothstep(.002,.0065,kind.x)),still=exp(-drag*flown.w),leaves=kick.y*flown.y;
		falls=smoothstep(.0,1.,(9.81*(1.-still)/drag-leaves*still)/(leaves+1.5));
		brink=sign(dot(face.xz,vec2(cos(turn),-sin(turn))))*spot.z/max(length(spot.yz),1e-5);
		normal_at=mat3(VIEW_MATRIX)*face;
		NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
		// The solid pieces of lump.gdshader leave the fine soil behind: thick at the tread, it
		// soon thins out between them. From afar they are too small to see and it stands for
		// them.
		float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),crumbly=smoothstep(.002,.0065,kind.x);
		flown.x*=mix(1.,mix(1.,.75,flown.y)*exp(-mix(mix(2.1,1.8,kind.w),1.2,smoothstep(.006,.022,pixel))*flown.w),crumbly);
		flown.x=max(0.,flown.x-.004);
		if(VERTEX.z>-.5) VERTEX=vec3(0.);
	}
}

// Single grains in a slice: how much one hides here, and its chance. They belong to the soil,
// so they fly with it and drift apart as it spreads, but each is a round dot on the screen
// however the slice lies. Where the slice has grown to twice its size, or comes twice as
// close, twice as many share it. `thick` is how much all of them hide, `wide` the pixels from
// the middle of one to its rim.
vec2 grains(vec2 at,float thick,float wide){
	vec2 dx=dFdx(at),dy=dFdy(at);
	float turn=dx.x*dy.y-dx.y*dy.x;
	if(abs(turn)<1e-12) return vec2(0.);
	mat2 pixels=mat2(vec2(dy.y,-dx.y),vec2(-dy.x,dx.x))*(1./turn);
	// Pixels between two lines that lie one apart, and the cells that fit between them.
	vec2 room=1./max(vec2(length(vec2(dx.x,dy.x)),length(vec2(dx.y,dy.y))),vec2(1e-6)),level=clamp(log2(room/(4.4*wide)),0.,12.);
	vec2 whole=floor(level),next=smoothstep(.35,.65,level-whole),best=vec2(0.);
	float all=thick/(PI*wide*wide*abs(turn));
	for(int k=0;k<4;k++){
		vec2 more=vec2(float(k&1),float(k>>1)),weight=mix(1.-next,next,more),n=exp2(whole+more);
		float few=min(.8,all/(n.x*n.y))*weight.x*weight.y;
		if(few<.004) continue;
		vec2 salt=vec2(patch_id.y*911.,0.)+(whole+more)*vec2(37.,59.);
		float y=at.y*n.y,row=floor(y),into=y-row;
		// A grain may lie anywhere across its row, so close to the next one that can reach in
		// here. And every row starts somewhere else. So they never stand in lines.
		for(int beside=0;beside<2;beside++){
			if(beside==1){
				if(min(into,1.-into)*room.y>(1.34*wide+.5)*n.y) break;
				row+=into<.5 ? -1. : 1.;
			}
			float x=at.x*n.x+chance(vec2(row,3.)+salt),c=chance(vec2(floor(x),row)+salt);
			if(c<few){
				float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),rim=wide*(.72+.62*d*d),edge=min(.5,(rim+.5)*n.x/room.x);
				vec2 off=pixels*(vec2(fract(x)-mix(edge,1.-edge,a),y-row-b)/n);
				float hides=clamp(rim-length(off)+.5,0.,1.);
				if(hides>best.x) best=vec2(hides,fract(c*1733.));
			}
		}
	}
	return best;
}

void fragment(){
	float age=flown.w,high=flown.y;
	vec3 n=unit(normal_at,VIEW);
	float toward=abs(dot(n,VIEW));
	// Too thin to see, so spare the reads.
	if(flown.x*toward<.0004) discard;
	float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	// Every lug tears out its own burst. They stand apart near the ground and blur into
	// one cloud as they rise. Fine threads run along the flight inside them. Crumbs and mud
	// soon break into clumps, or the last bursts would stand alone as bars.
	float curtain=step(1.,patch_id.y),pulse=spot.w,crumbly=smoothstep(.002,.0065,kind.x);
	float blur=max(smoothstep(.35,1.,high),crumbly)*smoothstep(.1,mix(.7,.45,crumbly),age);
	// Dry sand has none of that, or it would look drawn with a brush. Its grains fly on their
	// own. What is too fine to see between them is a haze that billows a little once it is
	// away from the tire.
	float cloud=.47+.28*smoothstep(.08,.5,age)*(textureLod(cloud_cells,vec2(pulse*.125+.3*high,high*.33+flown.z*.21),3.).r-.5);
	float fold=cloud,burst=cloud,thread=cloud,lump=cloud;
	if(crumbly>0.){
		fold=mix(cloud,textureLod(cloud_cells,vec2(pulse*.15625,high*.21+flown.z*.09),2.5).r,crumbly);
		burst=mix(cloud,textureLod(cloud_cells,vec2(pulse*.46875+.10*fold,high*.17-flown.z*.12+.31),4.+1.5*blur).r,crumbly);
		thread=mix(cloud,field(vec2(pulse*.625+high*.35,high*1.9+flown.z*.53+.13*fold)),crumbly);
		lump=mix(cloud,field(vec2(pulse*1.09375-.2*fold,high*4.6+flown.z*1.3)),crumbly);
	}
	float torn=smoothstep(mix(.36,.22,blur),mix(.62,.80,blur),mix(.62*burst+.38*fold,.5+.3*(burst-.5)+1.2*(lump-.5),crumbly*blur));
	float body=mix(.26+.3*crumbly,2.1-.4*crumbly,torn)*(.45+1.1*thread)*(.55+.9*lump);
	// Slices seen from their edge give way to those that face the eye.
	float tau=11.*flown.x*body*toward*smoothstep(.12,.45,toward);
	// A curtain is torn at its sides and its top, or a row of them would look like stairs.
	// What has just left the tire still hangs together.
	float loose=smoothstep(.0,.06,age),rim=length(vec2(flown.z*mix(.7,1.,loose),max(0.,high-.2)/.8*loose))+((lump-.5)*.5+(burst-.5)*.7+(thread-.5)*.4)*mix(.45,1.,loose);
	// Thick soil would still be solid close to its rim, so it is thinned before the tear.
	// Crumbs and mud hide more than sand that has spread as far.
	float dense=mix(3.4,2.8,crumbly);
	tau=mix(tau,dense*tau/(1.+.45*tau)*smoothstep(1.02+.05*crumbly,.12-.05*crumbly,rim)*smoothstep(-.02,.16,high)*smoothstep(1.,.62,max(high*loose,abs(flown.z))+.35*(lump-.5)),curtain);
	// A slow machine lays so much sand over each other that it would stand behind it like a
	// dune. So the body is thinned before it tears, into strands at its top, where it falls and
	// where it has its outline.
	float airy=(1.-crumbly)*(1.-curtain),wisp=.55*(burst-.5)+.55*(thread-.5)+.35*(lump-.5),firm=1.+.22*tau*airy;
	tau*=mix(1.,smoothstep(1.10,.47,high*loose+.55*falls+wisp)*mix(1.,smoothstep(.0,.55,abs(brink)-.6*wisp),loose),airy)/firm;
	// It comes apart in bursts and not all at once, so a plume has no end that stands like a wall.
	float apart=.31+.12*burst+.08*fold+.36*(crumbly>0.?mix(cloud,field(vec2(pulse*.625+.4*fold,high*3.7+flown.z*.4)),crumbly):cloud)+.8*(lump-.5);
	tau*=mix(1.,smoothstep(1.05*age-.30,1.05*age+.22,apart+.34*(1.-high)),mix(.75,1.,crumbly));
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	tau*=clamp((VERTEX.z-behind.z/behind.w)/mix(.10,.45,max(curtain,airy*falls)),0.,1.);
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	// Only what stands before the way ahead has to give way, not the root below it.
	tau*=1.-.86*regard.x*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)));
	tau*=smoothstep(.6,2.2,-VERTEX.z);
	if(tau<.002) discard;
	vec2 metres=vec2(spot.x*(local.y-patch_id.x)+spot.y*local.x,spot.z*local.x)+patch_id.yy*vec2(37.,19.);
	float size=max(kind.x*2.,1.35*pixel);
	// Fine soil is one body, and its grain only makes it a little thicker here and thinner
	// there. So where it thins out it fades evenly and leaves no bright dots.
	float grain=chance(floor(metres/size));
	float cover=1.-exp(-1.2*max(0.,tau-.015)*mix(1.,2.*grain,.6));
	float tone=mix(.5,grain,.35);
	float fill=1.-exp(-1.5*tau);
	float goo=smoothstep(.12,.6,kind.y),solid=max(goo,crumbly),skin=0.,clear=1.;
	// Farther away more of the pieces are smaller than a pixel and make a body between the
	// large ones, or only scattered dots would be left of it.
	solid*=1.-mix(.6*smoothstep(.004,.012,pixel)+.4*smoothstep(.012,.03,pixel),mix(smoothstep(.012,.045,pixel),.85*smoothstep(.0025,.008,pixel),goo),crumbly);
	if(solid>.01){
		float x=high*2.4+.13*flown.z,y=pulse+.6*flown.z,level=log2(clamp(spot.x/2.4,.06,2.)),over=0.;
		if(goo<1.) over+=(1.-goo)*crumbs(x*2.,y*2.,level);
		if(goo>0.) over+=goo*shreds(x,y,level);
		// Dense soil has no gaps, but its lumps still show.
		skin=smoothstep(.24,.68,over);
		// Where the pattern changes too fast from pixel to pixel, gaps and lit faces would
		// only be bright dots. There it is one body again.
		clear=1.-smoothstep(.06,.22,fwidth(over));
		solid*=mix(1.,clear,.8*goo);
		// The highest grains fly apart first, or the back of the plume would be a clean curve.
		over-=mix(.72,.29,fill)+.35*smoothstep(.07,.0,fill)+.30*smoothstep(.62,1.,high+.35*(lump-.5)+.25*(burst-.5));
		skin*=mix(1.,1.-exp(-16.*max(over,0.)),.7*solid);
		float edge=max(fwidth(over),.004);
		cover=mix(cover,smoothstep(-edge,edge,over),solid);
		tone=mix(tone,.12+.95*skin,solid);
	}
	// Sand thins out into single grains and not into mist, so the haze goes first.
	vec2 one=vec2(0.);
	if(crumbly<1.){
		float haze=1.-exp(-tau*mix(.24,1.1,smoothstep(.04,.9,tau)));
		one=grains(vec2(local.x,high),1.3*(1.-exp(-.9*tau)),max(.0016/pixel,.78))*vec2((1.-crumbly)*.94,1.);
		cover=mix(cover,1.-(1.-haze)*(1.-one.x),1.-crumbly);
		// Some catch the sun and some turn their dark side to the eye.
		tone=mix(tone,mix(.42,mix(-.45,1.30,one.y),one.x/max(cover,.01)),1.-crumbly);
	}
	// The sun is filtered on its way down through the plume, so the root stays dark and
	// saturated and the thin top lets it through. Slices that share the soil where the sheet
	// folds are each as dark as all of them. A strip without area has no face, and at the rim
	// of a triangle the share can run past its corners, so it is held above zero.
	// Bright sand hands the light on from grain to grain, so a thick body of it stays golden.
	float depth=tau*firm/max(folded,.05)*(1.-.6*goo);
	float deep=mix(1./(1.+.45*depth),exp(-1.05*depth),max(crumbly,curtain))*mix(.12,1.,smoothstep(.0,.62,high+.45*(lump-.5)));
	// From behind the soil flies at the eye, and only its strands tell it from the ground.
	deep*=mix(1.,.30+1.0*smoothstep(.22,.74,.55*thread+.45*burst),curtain);
	// Behind the front curtain stand all the others, and little light comes back from there.
	deep*=mix(1.,mix(.34,1.,smoothstep(.0,1.15,regard.z+.5*(lump-.5))),curtain*smoothstep(.55,.15,age));
	vec3 shade=earth*mix(vec3(.33,.30,.275),mix(vec3(1.04,1.02,1.),vec3(.78),crumbly),deep);
	ALBEDO=shade*(.72+.56*tone)*(.80+.5*lump)*weather;
	ALPHA=cover;
	ROUGHNESS=1.;
	SPECULAR=0.;
	relief=0.;
	if(solid>.01){
		// A piece bulges about a centimetre. Far away that is less than a pixel.
		vec2 slope=vec2(dFdx(skin),dFdy(skin));
		clear*=smoothstep(.007,.003,pixel)*(1.-smoothstep(.10,.30,length(slope)));
		vec2 bulge=slope*(.011*clear/pixel);
		bulge/=1.+.75*length(bulge);
		NORMAL=normalize(mix(NORMAL,vec3(-bulge,1.),.8*solid));
		relief=solid*clear;
		// Mud mirrors the sky a little. The glint of the sun is left to the solid lumps, on
		// a sheet this fine it would only be bright dots.
		float gloss=.6*goo*skin*relief;
		ROUGHNESS=mix(1.,.38,gloss);
		SPECULAR=.5*gloss;
	}
	AO=mix(.72,1.,deep);
	// Crumbs let no sun through.
	BACKLIGHT=vec3(deep*(1.-.75*crumbly));
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	float lit=.32+1.*through*BACKLIGHT.r;
	lit=mix(lit,.18+.80*max(0.,dot(NORMAL,LIGHT)),relief);
	// Sunlight that enters beside a shadow scatters into it. A lamp must not do that, or
	// it would light soil outside its beam.
	float reach=LIGHT_IS_DIRECTIONAL ? .14+.86*mix(ATTENUATION,sqrt(ATTENUATION),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*reach;
}
