// The lip that a curling wave throws ahead of itself. The sea has one height at
// every place and cannot hang over, so breaker.gdshader takes a crest over while it
// curls: a strip along the coast for each of the next waves, with the back of the
// wave, the lip, the hollow under it and the wall down to the trough. At both ends
// and before and after the throw it lies in the sea, which sinks out of its way.
// crash.gdshader throws up the water where the lip lands. Needs surf.gdshaderinc.
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D stations : filter_nearest, repeat_disable;  // Place and the way out to sea, sixty metres off
uniform float seconds;
instance uniform vec3 piece;   // Its first post, then how near the shore and how far out a wave can curl

const float SKEW=1.5;
const float REACH=.8;   // Of the height of the wave, ahead of the crest

struct Throw {
	Crest crest;
	Outline line;
	Shore shore;
	vec2 at,out_;      // Where the crest is, and the way out to sea
	float bed,pace,high;
	float fall;        // How far the lip has come down
	float down;        // How far the hollow behind it has filled up, or never opened
	float end;         // Where the trough begins, in heights ahead of the crest
	float shown;       // How much of it is there to draw
	bool kept;         // Or lies next to one that is, so the strip has to go on
};

vec4 post_at(float i){
	int at=int(i);
	return texelFetch(stations,ivec2(at%1024,at/1024),0);
}

// A crest at a place along the coast. One wave has one number along the whole
// piece of thirty-two posts, counted from the first that can curl. SKEW is how far the
// phase may differ along the piece.
Throw throw_at(float along,float number){
	float t=mod(seconds,720.)*(TAU/720.),tide=sea_tide(seconds),from=floor(along);
	vec4 middle=post_at(piece.x+16.),post=mix(post_at(piece.x+from),post_at(piece.x+min(32.,from+1.)),along-from);
	float phase=TAU*(ceil((roll_at(piece.y,dot(middle.xy+middle.zw*(piece.y-60.),ALONG),t).phase-SKEW)/TAU)+number);
	Roll roll=roll_at(60.,dot(post.xy,ALONG),t);
	float q=roll.way+(phase-roll.phase)/1.9,run=q>6.3246?q*q-40.:(q-6.3246)/.0790569;
	Throw w;
	w.out_=unit(post.zw,vec2(1.,0.));
	w.at=post.xy+w.out_*(run-60.);
	w.shown=0.;
	w.kept=false;
	w.crest=Crest(0.,0.,0.,0.);
	// Most crests are out of reach, too small or not breaking yet. They end here.
	if(run>piece.y-15. && run<piece.z+15.){
		w.shore=shore_at(w.at);
		float height=sets_at(w.shore,sea_storm(seconds));
		if(1.27*height*roll.share>1.1){
			for(int i=0;i<2;i++){
				roll=roll_at(-w.shore.inland,dot(w.at,ALONG),t);
				run=clamp(run-(roll.phase-phase)/roll.pace,-10.,330.);
				w.at=post.xy+w.out_*(run-60.);
				w.shore=shore_at(w.at);
			}
			roll=roll_at(-w.shore.inland,dot(w.at,ALONG),t);
			// The foot of a rock breaks the sea, but the crest runs on into the stone.
			w.bed=w.shore.sill;
			height=sets_at(w.shore,sea_storm(seconds));
			w.crest=shoaled(height*roll.share,height,shoal_at(w.shore,w.bed,tide),0.);
			w.high=max(.01,w.crest.high);
			w.pace=roll.pace;
			w.line=outline_of(w.crest,w.pace,0.);
			w.fall=fallen(w.crest);
			w.down=1.-hollow_of(w.crest);
			w.end=max(1.15,2.4*w.line.width/(w.pace*w.high));
			w.shown=smoothstep(0.,.08,w.crest.curl)*smoothstep(3.,1.5,abs(roll.phase-phase)/roll.pace);
			w.kept=w.crest.over>.6 && w.crest.over<2. && 12.49*w.shore.shelf>.12*sqrt(max(0.,w.crest.coming));
		}
	}
	return w;
}

// A lip never ends from one step to the next. Beside water that does not throw yet it comes
// down over a dozen metres, and in pieces. X is how far it has fallen, Y how near its end is.
vec2 shoulder(Throw w,float along,float number){
	float room=min(1.,.5*min(along,32.-along)),fall=3.*w.fall,least=w.fall,most=w.fall;
	for(int i=1;i<3;i++)for(int side=-1;side<2;side+=2){
		float there=throw_at(along+room*float(i*side),number).fall;
		fall+=float(3-i)*there;
		least=min(least,there);
		most=max(most,there);
	}
	fall/=9.;
	float end=(most-least)*room,coast=3.*(piece.x*32./33.+along);
	return vec2(clamp(fall+.8*end*fall*(1.-fall)*(1.3*sin(.52*coast)+.5*sin(1.04*coast+2.)),0.,1.),end);
}

// The front of the sea, by the heights ahead of the crest.
float front_at(Throw w,float u){return crested(w.line,-u*w.high*w.pace);}

// The outline from the crest to the trough before it. X is ahead of the crest and
// Y above the trough, both over the height. Z says how much of it is lip.
vec3 outline(Throw w,float j){
	float foot=w.line.foot,tip=REACH*w.fall,hollow=smoothstep(0.,.7,w.fall),young=smoothstep(0.,.12,w.fall);
	float ahead=clamp((j-5.)/22.,0.,1.)*w.end,plain=front_at(w,ahead);
	vec2 root=mix(vec2(tip,front_at(w,tip)),vec2(-.02,.80),hollow);
	vec3 at;
	if(j<=13.){
		float u=tip*clamp((j-5.)/8.,0.,1.);
		at=vec3(u,1.-(1.-foot)*u*u/(REACH*REACH),young);
	}else if(j<=18.){
		float t=(j-13.)/5.,u=mix(tip,root.x,t),top=1.-(1.-foot)*root.x*root.x/(REACH*REACH);
		at=vec3(u,1.-(1.-foot)*u*u/(REACH*REACH)-(top-root.y)*pow(max(0.,t),.77),mix(young,hollow,t));
	}else{
		float t=min(1.,(j-18.)/9.),s=1.-t,u=mix(tip,w.end,t);
		vec2 curl=s*s*s*vec2(-.02,.80)+3.*s*s*t*vec2(-.30,.76)+3.*s*t*t*vec2(-.24,foot)+t*t*t*vec2(w.end,foot);
		at=vec3(mix(vec2(u,front_at(w,u)),curl,hollow),hollow*smoothstep(1.,.7,t));
	}
	return mix(at,vec3(ahead,plain,0.),w.down);
}
