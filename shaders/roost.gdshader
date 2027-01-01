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
varying vec3 regard; // How far the eye looks along the plume at the way ahead, and from beside it, then metres over the tire's root

void vertex(){
	bool curtain=VERTEX.z>1.5;
	// Dry sand has no slices. See veil.gdshader.
	float share=curtain && INSTANCE_CUSTOM.w>0. ? 0. : wanted(middle-CAMERA_POSITION_WORLD,curtain)*coarse(quarters(INSTANCE_CUSTOM.y).x);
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
		normal_at=mat3(VIEW_MATRIX)*face;
		NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
		// The solid pieces of lump.gdshader leave the fine soil behind: thick at the tread, it
		// soon thins out between them. From afar they are too small to see and it stands for
		// them.
		float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
		flown.x*=mix(1.,.75,flown.y)*exp(-mix(mix(2.1,1.8,kind.w),1.2,smoothstep(.006,.022,pixel))*flown.w);
		flown.x=max(0.,flown.x-.004);
		if(VERTEX.z>-.5) VERTEX=vec3(0.);
	}
}

// Single pieces in a slice: how much one hides here, its chance and how its surface leans. They
// belong to the soil, so they fly with it and drift apart as it spreads, but each keeps its
// shape on the screen however the slice lies. Where the slice has grown to twice its size, or
// comes twice as close, twice as many share it. `thick` is how much all of them hide and `wide`
// the pixels from the middle of a common one to its rim.
vec4 pieces(vec2 at,mat2 pixels,float lot,float thick,float wide,float goo){
	// Pixels between two lines that lie one apart, and the cells that fit between them.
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
				if(min(into,1.-into)*room.y>(1.34*REACH*wide+.5)*n.y) break;
				row+=into<.5 ? -1. : 1.;
			}
			float x=at.x*n.x+chance(vec2(row,3.)+salt),c=chance(vec2(floor(x),row)+salt);
			if(c<few){
				float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),rim=wide*(.42+.92*d*d*d),edge=min(.5,(REACH*rim+.5)*n.x/room.x);
				vec2 off=pixels*(vec2(fract(x)-mix(edge,1.-edge,a),y-row-b)/n);
				vec3 one=piece(off,rim,a,b,goo);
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
	float curtain=step(1.,patch_id.y),pulse=spot.w,goo=smoothstep(.12,.6,kind.y);
	// Soil in the air is made of pieces that fly on their own, or it would look drawn with a
	// brush. What is too fine to see between them is a haze, and it comes in lumps.
	float cloud=textureLod(cloud_cells,vec2(pulse*.125+.3*high,high*.33+flown.z*.21),3.).r-.5;
	float lumps=textureLod(cloud_cells,vec2(pulse*.46875+.17*high,high*.8+flown.z*.37),2.5).r-.5;
	cloud=.47+.18*cloud+.22*lumps;
	float blur=smoothstep(.1,.45,age);
	float torn=smoothstep(mix(.36,.22,blur),mix(.62,.80,blur),cloud);
	float body=mix(.56,1.7,torn)*(.45+1.1*cloud)*(.55+.9*cloud);
	// Slices seen from their edge give way to those that face the eye.
	float tau=11.*flown.x*body*toward*smoothstep(.12,.45,toward);
	// A curtain is torn at its sides and its top, or a row of them would look like stairs.
	// What has just left the tire still hangs together.
	float loose=smoothstep(.0,.06,age),rim=length(vec2(flown.z*mix(.7,1.,loose),max(0.,high-.2)/.8*loose))+1.6*(cloud-.5)*mix(.45,1.,loose);
	// Thick soil would still be solid close to its rim, so it is thinned before the tear.
	tau=mix(tau,2.8*tau/(1.+.45*tau)*smoothstep(1.07,.07,rim)*smoothstep(-.02,.16,high)*smoothstep(1.,.62,max(high*loose,abs(flown.z))+.35*(cloud-.5)),curtain);
	tau*=mix(smoothstep(1.25,.60,high*loose+1.45*(cloud-.5)),1.,curtain);
	// Once it has left the ground its lower edge is as loose as the upper one.
	tau*=mix(1.,smoothstep(-.02,.20,high+.5*(cloud-.5)),(1.-curtain)*smoothstep(.03,.18,age));
	// It comes apart in lumps and not all at once, so a plume has no end that stands like a wall.
	float apart=.31+.56*cloud+.8*(cloud-.5);
	tau*=smoothstep(1.05*age-.30,1.05*age+.22,apart+.34*(1.-high));
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	tau*=clamp((VERTEX.z-behind.z/behind.w)/mix(.10,.45,curtain),0.,1.);
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	// Only what stands before the way ahead has to give way, not the root below it.
	tau*=1.-.86*regard.x*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)));
	tau*=smoothstep(.6,2.2,-VERTEX.z);
	if(tau<.002) discard;
	// It thins out into single pieces and not into mist, so the haze goes first. Crumbs leave
	// little of it and mud next to none.
	float haze=1.-exp(-tau*mix(mix(.12,.15,goo),mix(.75,1.2,goo),smoothstep(mix(.04,.10,goo),mix(.9,1.1,goo),tau)));
	float thick=1.6*(1.-exp(-.9*tau)),turn=dx.x*dy.y-dx.y*dy.x;
	vec4 one=vec4(0.);
	if(abs(turn)>1e-12){
		mat2 pixels=mat2(vec2(dy.y,-dx.y),vec2(-dy.x,dx.x))*(1./turn);
		float lot=patch_id.y*911.;
		// From dust to lumps. What is large lies in front. What is too small to see from here
		// adds to the haze, or an even screen of dots would be left of it.
		vec3 wide=kind.x*mix(1.,1.5,goo)*vec3(.17,.48,1.25)/pixel,share=vec3(.55,.55,.35)*thick,lost=share*smoothstep(vec3(1.5),vec3(.5),wide);
		haze=1.-(1.-haze)*exp(-.5*(lost.x+lost.y+lost.z));
		share-=lost;
		wide=max(wide,vec3(.78));
		for(int k=0;k<3;k++){
			vec4 next=pieces(at,pixels,lot+float(k)*17.,share[k],wide[k],goo);
			one=vec4(1.-(1.-one.x)*(1.-next.x),mix(one.yzw,next.yzw,next.x));
		}
	}
	float cover=1.-(1.-haze)*(1.-one.x),single=one.x/max(cover,.01);
	// Some catch the sun and some turn their dark side to the eye.
	float tone=mix(.60,mix(mix(-.35,-.1,goo),mix(1.6,1.1,goo),one.y),single);
	// The sun is filtered on its way down through the plume, so the root stays dark and
	// saturated and the thin top lets it through. Slices that share the soil where the sheet
	// folds are each as dark as all of them. A strip without area has no face, and at the rim
	// of a triangle the share can run past its corners, so it is held above zero.
	float depth=tau/max(folded,.05)*(1.-.6*goo);
	float deep=exp(-.70*depth)*mix(.12,1.,smoothstep(.0,.62,high+.45*(cloud-.5)));
	// From behind the soil flies at the eye, and only its lumps tell it from the ground.
	deep*=mix(1.,.30+smoothstep(.22,.74,cloud),curtain);
	// Behind the front curtain stand all the others, and little light comes back from there.
	deep*=mix(1.,mix(.34,1.,smoothstep(.0,1.15,regard.z+.5*(cloud-.5))),curtain*smoothstep(.55,.15,age));
	vec3 shade=earth*mix(vec3(.33,.30,.275),vec3(.78),deep);
	ALBEDO=shade*(.72+.56*tone)*(.80+.5*cloud)*weather;
	ALPHA=cover;
	// Up close the sun shapes every piece. Farther away they are one cloud.
	relief=.8*smoothstep(.010,.003,pixel)*mix(.9,1.,single);
	NORMAL=normalize(mix(NORMAL,vec3(one.zw,1.),.8*single));
	// Wet mud mirrors the sky a little.
	float gloss=.6*goo*relief*single;
	ROUGHNESS=mix(1.,.38,gloss);
	SPECULAR=.5*gloss;
	AO=mix(.72,1.,deep);
	// Crumbs let little sun through.
	BACKLIGHT=vec3(.25*deep);
}
