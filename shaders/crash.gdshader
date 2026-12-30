shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled, skip_vertex_transform;
// Water that leaves a curling wave: a veil blown back off the crest, rags along the
// falling edge and what jumps up where the lip lands. VERTEX is the place along the
// piece, a number of its own and the crest it belongs to, UV its corner.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
#include "res://shaders/breaker.gdshaderinc"
uniform sampler2D opaque_depth : hint_depth_texture, filter_nearest, repeat_disable;
varying vec4 drop;     // A place in the noise, how torn it is and how much there is of it
varying vec3 light_at;
varying vec2 heading;  // Which way it flies on the screen
varying float girth;

void vertex(){
	vec3 own=VERTEX;
	Throw w=throw_at(own.x,own.z);
	VERTEX=vec3(0.,0.,1.);
	drop=vec4(0.);
	if(w.shown>0. && w.crest.over>.97 && w.crest.over<2.4){
		vec4 rand=fract((own.y+1.)*vec4(.61803399,.754877666,.56984029,.8191725));
		float speed=.62832/w.pace,scale=sqrt(w.high);
		// How fast the wave outgrows the water under it, in shares a second.
		float hurry=w.crest.over*speed*max(.05,w.shore.shelf)*.78*w.crest.over/max(.1,w.crest.coming);
		float age,ahead,up,there;
		vec2 fly;
		if(rand.w<.5){
			// The wave runs on under the drops that its crest lets go.
			age=1.2*fract(seconds/1.2+rand.x);
			float then=w.crest.over-hurry*age;
			there=smoothstep(.98,1.03,then)*(1.-smoothstep(1.2,1.35,then))*smoothstep(0.,.08,age)*(1.-smoothstep(.45,1.2,age));
			fly=vec2(-.5*speed*(.8+.4*rand.z),scale*(.5+1.1*rand.y)-2.6*age);
			ahead=fly.x*age+.1*w.high;
			up=w.high*(1.-still_of(w.line))+(fly.y+1.3*age)*age;
			girth=.18+.07*w.high+(.5+.4*rand.z)*age;
			drop.z=1.;
		}else if(rand.w<.68){
			float along=w.fall*(.9+.14*rand.x);
			age=0.;
			there=smoothstep(.1,.35,w.fall)*(1.-smoothstep(1.2,1.3,w.crest.over));
			ahead=REACH*w.high*along;
			up=w.high*(1.-still_of(w.line)-along*along);
			fly=vec2(.4,-along)*scale*4.;
			girth=.12+.07*w.high*(.6+.8*rand.y);
			drop.z=.75;
		}else{
			age=(w.crest.over-1.18)/hurry-1.3*rand.x*rand.x;
			there=step(0.,age)*smoothstep(0.,.06,age)*(1.-smoothstep(.55,1.3,age));
			float jump=scale*mix(1.,3.3,rand.y*rand.y)*exp(-.5*rand.x);
			ahead=REACH*w.high-(.2+.35*rand.z)*speed*age+(rand.z-.4)*.3*w.high;
			up=-.12*w.high+jump*age-4.905*age*age;
			fly=vec2(.3*speed*(rand.z-.6),jump-9.81*age);
			girth=.2+.08*w.high*(.6+.8*rand.z)+.65*age;
			drop.z=clamp(.25+age,0.,1.);
		}
		if(there>0.){
			vec2 p=w.at-w.out_*ahead;
			vec3 at=vec3(p.x,sea_tide(seconds)+up,p.y);
			drop=vec4(rand.yz*7.+fract(own.x*7.31),drop.z,w.shown*there);
			light_at=open_shade(at);
			// It stands a little before the water it came from, which would cut it off.
			vec3 seen=(VIEW_MATRIX*vec4(at,1.)).xyz;
			heading=normalize((mat3(VIEW_MATRIX)*vec3(-w.out_.x*fly.x,fly.y,-w.out_.y*fly.x)).xy+vec2(0.,1e-3));
			vec2 q=(UV-.5)*vec2(2.,-2.)*girth;
			q=heading*q.y*1.35+vec2(heading.y,-heading.x)*q.x;
			VERTEX=max(.3,1.-(.5+1.5*girth)/max(1.,length(seen)))*(seen+vec3(q,0.));
		}
	}
}

// Sharp drops, one to a cell at most. Too small to see, they are an even haze.
float drops(vec2 q,float cells,float share){
	vec2 at=q*cells,cell=floor(at);
	vec3 h=fract(vec3(cell.xyx)*vec3(.1031,.1030,.0973));
	h+=dot(h,h.yxz+33.33);
	h=fract((h.xxy+h.yzz)*h.zyx);
	float size=mix(.08,.36,h.z*h.z*h.z),blur=length(fwidth(at));
	vec2 off=fract(at)-.5-(h.xy-.5)*(1.-2.*size);
	float dot_=step(fract(h.x*17.+h.y*5.),share)*(1.-smoothstep(size-.5*blur,size+.5*blur+.04,length(off)));
	return mix(dot_,.13*share,smoothstep(.45,1.1,blur));
}

void fragment(){
	vec2 q=UV*2.-1.;
	float loose=drop.z,shell=1.-dot(q,q);
	// Strands lie along the flight.
	vec2 xy=drop.xy+vec2(.13,.08)*q*(1.+girth);
	float broad=texture(cloud_cells,xy).r-.5,fine=texture(cloud_cells,xy*4.3+.2*broad).r-.5,grain=texture(cloud_cells,xy*17.).r-.5;
	float thick=shell*1.1-.45+1.4*broad+1.4*fine+1.3*grain;
	float sheet=smoothstep(.0,.4,thick-1.4*loose)*(.85-.5*loose);
	float share=clamp(.75*shell+1.2*broad+.6*fine,0.,1.)*smoothstep(0.,.25,shell);
	float wet=max(sheet,max(drops(q+drop.xy,9.+6.*girth,share),.8*drops(q*1.13+drop.yx,19.+13.*girth,share)));
	float depth=textureLod(opaque_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	ALPHA=drop.w*wet*smoothstep(0.,girth*.5,VERTEX.z-behind.z/max(behind.w,.0001))*smoothstep(.5,1.6,-VERTEX.z);
	ALBEDO=light_at*vec3(.74,.82,.85)*(.88+.5*(broad+fine)*(1.-loose));
}

void light(){
	float glint=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(.42+.9*glint)/PI*mix(.3,1.,ATTENUATION);
}
