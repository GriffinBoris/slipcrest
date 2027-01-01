shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx;
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/soil.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying flat vec3 earth;
varying flat vec4 kind; // Metres across a grain, sticky, wet and hard
varying vec2 local;
varying vec3 weather;
varying vec3 normal_at;
varying float folded; // The share that a slice keeps where strips lie on top of each other
varying float falls; // From 0 while it still rises to 1 where it comes down as fast as it left
varying float brink; // Near zero where the paths of the grains touch and the plume has its outline, turned over beyond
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

// Single pieces in a slice: how much one hides here, its chance and how its surface leans. They
// belong to the soil, so they fly with it and drift apart as it spreads, but each keeps its
// shape on the screen however the slice lies. Where the slice has grown to twice its size, or
// comes twice as close, twice as many share it. `thick` is how much all of them hide and `wide`
// the pixels from the middle of a common one to its rim.
vec4 pieces(vec2 at,mat2 pixels,float lot,float thick,float wide,float crumbly,float goo){
	// Pixels between two lines that lie one apart, and the cells that fit between them.
	float much=mix(1.,REACH,crumbly);
	float area=abs(determinant(pixels));
	vec2 room=area/max(vec2(length(pixels[1]),length(pixels[0])),vec2(1e-6)),level=clamp(log2(room/(4.4*wide)),0.,12.),whole=floor(level),next=smoothstep(.35,.65,level-whole);
	float all=thick*area/(PI*wide*wide);
	vec4 best=vec4(0.);
	for(int k=0;k<4;k++){
		vec2 more=vec2(float(k&1),float(k>>1)),weight=mix(1.-next,next,more),n=exp2(whole+more);
		float few=min(.8,all/(n.x*n.y))*weight.x*weight.y;
		if(few<.004) continue;
		vec2 salt=vec2(lot,0.)+(whole+more)*vec2(37.,59.);
		float y=at.y*n.y,row=floor(y),into=y-row;
		// A piece may lie anywhere across its row, so close to the next one that can reach in
		// here. And every row starts somewhere else. So they never stand in lines.
		for(int beside=0;beside<2;beside++){
			if(beside==1){
				if(min(into,1.-into)*room.y>(1.34*much*wide+.5)*n.y) break;
				row+=into<.5 ? -1. : 1.;
			}
			float x=at.x*n.x+chance(vec2(row,3.)+salt),c=chance(vec2(floor(x),row)+salt);
			if(c<few){
				float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),rim=wide*mix(.72+.62*d*d,.42+.92*d*d*d,crumbly),edge=min(.5,(much*rim+.5)*n.x/room.x);
				vec2 off=pixels*(vec2(fract(x)-mix(edge,1.-edge,a),y-row-b)/n);
				vec3 one=piece(off,rim,a,b,crumbly,goo);
				if(one.x>best.x) best=vec4(one.x,fract(c*1733.),one.yz);
			}
		}
	}
	return best;
}

void fragment(){
	float age=flown.w,high=flown.y;
	vec3 n=unit(normal_at,VIEW);
	float toward=abs(dot(n,VIEW));
	vec2 at=vec2(local.x,high),dx=dFdx(at),dy=dFdy(at);
	// Too thin to see, so spare the reads.
	if(flown.x*toward<.0004) discard;
	float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	float curtain=step(1.,patch_id.y),pulse=spot.w,crumbly=smoothstep(.002,.0065,kind.x),goo=crumbly*smoothstep(.12,.6,kind.y);
	// Soil in the air is made of pieces that fly on their own, or it would look drawn with a
	// brush. What is too fine to see between them is a haze. It billows a little once it is
	// away from the tire, and crumbs and mud come in lumps from the start.
	float cloud=textureLod(cloud_cells,vec2(pulse*.125+.3*high,high*.33+flown.z*.21),3.).r-.5;
	float lumps=crumbly>0. ? textureLod(cloud_cells,vec2(pulse*.46875+.17*high,high*.8+flown.z*.37),2.5).r-.5 : 0.;
	cloud=.47+mix(.28*smoothstep(.08,.5,age)*cloud,.18*cloud+.22*lumps,crumbly);
	float blur=max(smoothstep(.35,1.,high),crumbly)*smoothstep(.1,mix(.7,.45,crumbly),age);
	float torn=smoothstep(mix(.36,.22,blur),mix(.62,.80,blur),cloud);
	float body=mix(.26+.3*crumbly,2.1-.4*crumbly,torn)*(.45+1.1*cloud)*(.55+.9*cloud);
	// Slices seen from their edge give way to those that face the eye.
	float tau=11.*flown.x*body*toward*smoothstep(.12,.45,toward);
	// A curtain is torn at its sides and its top, or a row of them would look like stairs.
	// What has just left the tire still hangs together.
	float loose=smoothstep(.0,.06,age),rim=length(vec2(flown.z*mix(.7,1.,loose),max(0.,high-.2)/.8*loose))+1.6*(cloud-.5)*mix(.45,1.,loose);
	// Thick soil would still be solid close to its rim, so it is thinned before the tear.
	// Crumbs and mud hide more than sand that has spread as far.
	float dense=mix(3.4,2.8,crumbly);
	tau=mix(tau,dense*tau/(1.+.45*tau)*smoothstep(1.02+.05*crumbly,.12-.05*crumbly,rim)*smoothstep(-.02,.16,high)*smoothstep(1.,.62,max(high*loose,abs(flown.z))+.35*(cloud-.5)),curtain);
	// A slow machine lays so much sand over each other that it would stand behind it like a
	// dune. So the body is thinned at its top, where it falls and where it has its outline.
	float airy=1.-curtain,wisp=1.45*(cloud-.5),firm=1.+.22*tau*airy*(1.-crumbly);
	tau*=mix(1.,smoothstep(mix(1.10,1.25,crumbly),mix(.47,.60,crumbly),high*loose+.55*falls*(1.-crumbly)+wisp)*mix(1.,smoothstep(.0,.55,abs(brink)-.6*wisp),loose*(1.-crumbly)),airy)/firm;
	// It comes apart in lumps and not all at once, so a plume has no end that stands like a wall.
	float apart=.31+.56*cloud+.8*(cloud-.5);
	tau*=mix(1.,smoothstep(1.05*age-.30,1.05*age+.22,apart+.34*(1.-high)),mix(.75,1.,crumbly));
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	tau*=clamp((VERTEX.z-behind.z/behind.w)/mix(.10,.45,max(curtain,airy*falls*(1.-crumbly))),0.,1.);
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	// Only what stands before the way ahead has to give way, not the root below it.
	tau*=1.-.86*regard.x*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)));
	tau*=smoothstep(.6,2.2,-VERTEX.z);
	if(tau<.002) discard;
	// It thins out into single pieces and not into mist, so the haze goes first. Crumbs leave
	// little of it and mud next to none.
	float haze=1.-exp(-tau*mix(mix(.24,mix(.12,.15,goo),crumbly),mix(mix(1.1,.75,crumbly),1.2,goo),smoothstep(mix(.04,.10,goo),mix(.9,1.1,goo),tau)));
	float thick=mix(1.3,1.6,crumbly)*(1.-exp(-.9*tau)),turn=dx.x*dy.y-dx.y*dy.x;
	vec4 one=vec4(0.);
	if(abs(turn)>1e-12){
		mat2 pixels=mat2(vec2(dy.y,-dx.y),vec2(-dy.x,dx.x))*(1./turn);
		float lot=patch_id.y*911.;
		if(crumbly<=0.) one=pieces(at,pixels,lot,thick,max(.0016/pixel,.78),0.,0.);
		else{
			// From dust to lumps. What is large lies in front. What is too small to see from here
			// adds to the haze, or an even screen of dots would be left of it.
			vec3 wide=kind.x*mix(1.,1.5,goo)*vec3(.17,.48,1.25)/pixel,share=mix(vec3(1.,0.,0.),vec3(.55,.55,.35),crumbly)*thick,lost=share*crumbly*smoothstep(vec3(1.5),vec3(.5),wide);
			haze=1.-(1.-haze)*exp(-.5*(lost.x+lost.y+lost.z));
			share-=lost;
			wide=max(wide,vec3(.78));
			for(int k=0;k<3;k++){
				vec4 next=pieces(at,pixels,lot+float(k)*17.,share[k],wide[k],crumbly,goo);
				one=vec4(1.-(1.-one.x)*(1.-next.x),mix(one.yzw,next.yzw,next.x));
			}
		}
	}
	one.x*=mix(.94,1.,crumbly);
	float cover=1.-(1.-haze)*(1.-one.x),single=one.x/max(cover,.01);
	// Some catch the sun and some turn their dark side to the eye.
	float tone=mix(mix(.42,.60,crumbly),mix(mix(-.45,mix(-.35,-.1,goo),crumbly),mix(1.30,mix(1.6,1.1,goo),crumbly),one.y),single);
	// The sun is filtered on its way down through the plume, so the root stays dark and
	// saturated and the thin top lets it through. Slices that share the soil where the sheet
	// folds are each as dark as all of them. A strip without area has no face, and at the rim
	// of a triangle the share can run past its corners, so it is held above zero.
	// Bright sand hands the light on from grain to grain, so a thick body of it stays golden.
	float depth=tau*firm/max(folded,.05)*(1.-.6*goo);
	float deep=mix(1./(1.+.45*depth),exp(-mix(1.05,.70,crumbly)*depth),max(crumbly,curtain))*mix(.12,1.,smoothstep(.0,.62,high+.45*(cloud-.5)));
	// From behind the soil flies at the eye, and only its lumps tell it from the ground.
	deep*=mix(1.,.30+smoothstep(.22,.74,cloud),curtain);
	// Behind the front curtain stand all the others, and little light comes back from there.
	deep*=mix(1.,mix(.34,1.,smoothstep(.0,1.15,regard.z+.5*(cloud-.5))),curtain*smoothstep(.55,.15,age));
	vec3 shade=earth*mix(vec3(.33,.30,.275),mix(vec3(1.04,1.02,1.),vec3(.78),crumbly),deep);
	ALBEDO=shade*(.72+.56*tone)*(.80+.5*cloud)*weather;
	ALPHA=cover;
	// Up close the sun shapes every piece. Farther away they are one cloud.
	relief=.8*crumbly*smoothstep(.010,.003,pixel)*mix(.9,1.,single);
	NORMAL=normalize(mix(NORMAL,vec3(one.zw,1.),.8*single*crumbly));
	// Wet mud mirrors the sky a little.
	float gloss=.6*goo*relief*single;
	ROUGHNESS=mix(1.,.38,gloss);
	SPECULAR=.5*gloss;
	AO=mix(.72,1.,deep);
	// Crumbs let no sun through.
	BACKLIGHT=vec3(deep*(1.-.75*crumbly));
}
