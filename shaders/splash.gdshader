shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx, shadows_disabled;
// Water in the air. It leaves as a clear film, which tears into holes and strings, then
// flies on as single drops and a cloud of fine spray. The faster it leaves, the sooner air
// beats it into clusters of white drops, which fly apart until each drop falls alone. All
// share the flight of the soil in roost.gdshader. VERTEX is a corner, or in a film the end
// of the strip, how high the water left and which side. UV is the turn when little is thrown
// and the place in a row of beads, UV2 a chance and the kind: fine spray, a single drop, a
// film or a cluster. See WheelSpray.Water.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"

const float DROP=1.,FILM=2.,CLUSTER=3.;
// How many drops a cluster has across.
const float ACROSS=30.;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 body_ball; // The machine, and how far it reaches
varying flat float kind;
varying vec2 corner; // From the middle to 1, or in a film how high it holds together
// How much water the eye looks through, metres over the water that it left and its age. Then
// the length of a film in metres, the width of a drop in pixels, how far flecks draw out or
// how much sun reaches a cluster.
varying vec4 state;
// The place in a pattern that belongs to the whole throw, so no piece shows on its own:
// metres beside its middle for spray, height and pulse of the lugs for a film.
varying vec2 at_pattern;
varying vec2 flow; // Metres along the flight and across it for spray, from the middle of a drop
// The colour of the water in this light, and how clear it is.
varying vec4 tinted;
varying flat vec3 cells; // The room of one drop in a cluster, along the flight and across it, and a chance

void vertex(){
	kind=UV2.y;
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x);
	vec3 to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	vec3 kick0=vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z);
	vec3 kick1=COLOR.xyz;
	float strip_age=MODEL_MATRIX[3].x;
	vec2 amount=ends(COLOR.w)*4.;
	vec2 step_pulse=ends(MODEL_MATRIX[3].y)*vec2(.1,4.);
	vec2 pulse_turn=ends(MODEL_MATRIX[3].z)*vec2(64.,TAU);
	float pulse0=pulse_turn.x;
	vec3 left=vec3(cos(pulse_turn.y),0.,-sin(pulse_turn.y));
	vec2 open=ends(INSTANCE_CUSTOM.x)*vec2(8.,PI);
	float girth=ends(abs(INSTANCE_CUSTOM.w)).y;
	// Seconds of water in this strip. A fast tire hits more of it. A crown leaves in rings, 20 a second.
	bool ring=step_pulse.x==0.;
	float span=ring ? .05 : max(step_pulse.x,distance(from,to)/12.);
	vec3 stain=unpack(INSTANCE_CUSTOM.z);
	tinted=vec4(stain,smoothstep(.35,.80,stain.g));
	float air=INSTANCE_CUSTOM.y;
	if(kind==FILM){
		float k=VERTEX.x,high=.94*VERTEX.y,side=pushed(open) ? 0. : VERTEX.z,mass=mix(amount.x,amount.y,k),age=max(0.,strip_age-k*step_pulse.x);
		// The more water there is, the longer it holds together. Worn is its age in that sense.
		float worn=age*(1.+9.*air)/(.80+.24*min(mass,3.));
		// Water that is pushed aside is one film, a tail has two.
		bool spare=pushed(open) && VERTEX.z>0.;
		VERTEX=vec3(0.);
		if(worn<.48 && !spare){
			float other=max(0.,strip_age-(1.-k)*step_pulse.x),pulse=pulse0+k*step_pulse.y,beyond=pulse0+(1.-k)*step_pulse.y;
			vec3 begin=k<.5 ? from : to,kick=k<.5 ? kick0 : kick1;
			vec3 p=fly(begin,kick,left,open,girth,age,high,side,1.)+tumble(pulse,high,side,age,1.);
			vec3 up=(fly(begin,kick,left,open,girth,age,high+.04,side,1.)+tumble(pulse,high+.04,side,age,1.)-p)/.04;
			vec3 on=fly(k<.5 ? to : from,k<.5 ? kick1 : kick0,left,open,girth,other,high,side,1.)+tumble(beyond,high,side,other,1.)-p;
			vec3 face=cross(up,k<.5 ? on : -on);
			float area=length(face);
			state=vec4(2.6*mass*span/(area+.02),p.y-from.y,worn,length(up));
			// A ring is a few metres long, not 64 lugs.
			at_pattern=vec2(high,pulse*(ring ? .125 : 1.)+side*3.);
			// No two stretches of a sheet are equally tall.
			corner=vec2(.05+.07*min(mass,3.)+.80*textureLod(cloud_cells,vec2(.37,at_pattern.y*.125),0.).r+.40*textureLod(cloud_cells,vec2(.81,at_pattern.y*.375),0.).r,0.);
			NORMAL=mat3(VIEW_MATRIX)*(area>1e-6 ? face/area : vec3(0.,1.,0.));
			tinted.rgb*=open_shade(p);
			VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
		}
	}
	else if(kind==CLUSTER){
		float lot=fract(from.x*3.7+from.z*5.3),id=UV2.x*157.+lot*61.;
		vec4 r=chances(id),s=chances(id+19.7);
		float k=r.x*5.-2.,full=1.-exp(-1.3*mix(amount.x,amount.y,r.x)),age=strip_age-k*step_pulse.x;
		corner=VERTEX.xy;
		VERTEX=vec3(0.);
		if(UV.x<air*(.3+.7*full) && age>.004){
			// One in four has come loose. Its drops fly wide around the rest, each cluster its own way.
			// The others go the same way sooner or later, and until then they grow unlike: a few
			// large ragged bodies among many scraps.
			bool wild=fract(r.w*7.3)<.25;
			vec4 own=chances(id+43.1);
			float old=smoothstep(.03,.18,age),loose=wild ? 1. : max(smoothstep(0.,.3,age-mix(.10,.9,own.x)),old*smoothstep(.42,.15,own.z));
			float share=fract(UV.x+lot+.08*r.y),side=(r.z+s.y-1.)*(wild ? 1.7 : 1.);
			float high=share<.5 ? sqrt(.5*share) : 1.-sqrt(.5-.5*share);
			high=pushed(open) ? high*.8 : .14+.86*high;
			vec3 begin=mix(from,to,k),kick=mix(kick0,kick1,clamp(k,0.,1.));
			// Neighbours draw together into bodies and leave gaps between them. The pattern stays
			// where the water left, and whole waves of it fit into 64 metres.
			vec2 bunch=fract(begin.xz/64.)*11.+high*vec2(.23,.31);
			high=clamp(high+.7*(textureLod(cloud_cells,bunch,0.).r-.5),0.,1.);
			vec3 own_kick=kick*(1.+.4*(textureLod(cloud_cells,bunch+.41,0.).r-.5))*(wild ? mix(.70,1.32,s.z) : mix(.84,1.12,s.z));
			vec3 p=fly(begin,own_kick,left,open,girth,age,high,side,1.),middle_way=fly(begin,kick,left,open,girth,age,.45,0.,1.);
			vec3 way=launch(own_kick,left,open,high,side)*exp(-slowed(high,1.)*age);
			way.y-=9.81*age;
			vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,pace=mat3(VIEW_MATRIX)*way;
			float turned=atan(pace.y,pace.x+1e-4)+2.2*(own.y-.5)*old;
			vec2 along=vec2(cos(turned),sin(turned));
			float grown=(.05+.06*s.w+(.030+.045*r.w)*length(way)*min(age,.8))*(1.+.5*loose)*mix(1.,.6+1.3*own.z*own.z*own.z,old);
			vec2 size=grown*vec2(1.+min(2.2,.20*length(pace.xy))*mix(1.,own.w,old),.9);
			// The core is solid. Towards its rim and its top a throw breaks up.
			float cover=full*(1.7-.7*abs(side)-1.6*abs(high-.45))*smoothstep(.004,.05,age)*(1.-smoothstep(1.2,1.9,age))*smoothstep(1.5,4.5,-seen.z);
			cover=mix(cover,min(cover,.34),loose);
			if(cover>.01 && p.y-from.y>-.12-size.y && seen.z<-.5){
				flow=corner*size;
				vec2 put=along*flow.x+vec2(-along.y,along.x)*flow.y;
				seen.xy+=put;
				vec3 at=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz,off=at-middle_way;
				// Some of it is still drawn out into strings.
				cells=vec3(clamp(size.y,.15,.36)*(2./ACROSS)*vec2(1.25+1.3*smoothstep(.6,.9,s.x),1.),floor(r.y*97.));
				// The side of the throw that is turned to the sun is white, the other lies in its shade.
				state=vec4(cover,at.y-from.y,age,.5+.5*dot(off,key_ray)/(.10+.16*length(kick)*age+.5*open.x*age));
				vec3 still=off+begin-vec3(64.*floor(from.x/64.),from.y,64.*floor(from.z/64.));
				at_pattern=vec2(abs(INV_VIEW_MATRIX[0].z)>abs(INV_VIEW_MATRIX[0].x) ? still.z : still.x,still.y);
				// Each cluster is lit like a ball.
				NORMAL=vec3(put/size.x,.6);
				tinted.rgb*=open_shade(p);
				VERTEX=seen;
			}
		}
	}
	else{
		bool drop=kind==DROP;
		float lot=fract(from.x*3.7+from.z*5.3),id=UV2.x*157.+lot*61.;
		vec4 r=chances(id),s=chances(id+19.7);
		// It may leave a little before or after its strip, or the strips would stand side by side
		// like the teeth of a comb.
		float k=drop ? r.x*3.-1. : r.x*7.-3.,mass=mix(amount.x,amount.y,r.x),age=strip_age-k*step_pulse.x;
		corner=VERTEX.xy;
		VERTEX=vec3(0.);
		if(UV.x<mass*1.6 && age>0.){
			// Beads differ in size but share the rest, apart from a little of the height.
			float bead=drop ? chances(id*3.1+UV.y*53.).x : 0.;
			vec3 begin=mix(from,to,k),kick=mix(kick0,kick1,r.x),own_kick=kick*(drop ? mix(.74,1.30,s.z*s.z)+.05*UV.y : mix(.78,1.14,s.z));
			// Every strip spreads over the whole height, or gaps would show, but most leaves in the
			// middle. Drops also fly beside it.
			float share=fract(UV.x+lot+.08*r.y),side=(r.z+s.y-1.)*(drop ? 1.7 : 1.1);
			float high=share<.5 ? sqrt(.5*share) : 1.-sqrt(.5-.5*share);
			if(!pushed(open)) high=.25+.75*high;
			if(drop) high=clamp(high+(UV.y-.5)*mix(.03,.16,r.w)+.02*(bead-.5),0.,1.);
			vec3 p=fly(begin,own_kick,left,open,girth,age,high,side,1.);
			vec3 way=launch(own_kick,left,open,high,side)*exp(-slowed(high,1.)*age);
			way.y-=9.81*age;
			vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,pace=mat3(VIEW_MATRIX)*way;
			vec2 size,along=normalize(pace.xy+vec2(1e-4));
			float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),tau,wide;
			if(drop){
				// It is a streak as long as it flies in 1/300 s, and never thinner than a pixel.
				wide=mix(.0013,.0085,bead*bead*bead*bead)*(1.+air);
				size=vec2(.0016*length(pace.xy),0.)+max(wide,.6*pixel);
				tau=min(1.,wide/(.6*pixel))*smoothstep(.02,.12,age)*(1.-smoothstep(1.5,2.,age));
				wide/=pixel;
			}
			else{
				float grown=(.09+.09*s.w)*(1.+3.2*age)+.055*length(way)*min(age,.5);
				// It is drawn out along its flight.
				size=grown*vec2(1.+min(.7,.12*length(pace.xy)),1.);
				tau=mix(.6,.2,air)*min(mass,2.5)*span*smoothstep(.02,.22,age)/(grown*grown+.01);
				wide=clamp(.002*length(pace.xy)/pixel,1.,4.);
			}
			tau*=smoothstep(.7,2.4,-seen.z);
			if(tau>.004 && p.y-from.y>-.12-size.y && seen.z<-.5){
				flow=corner*size;
				vec2 put=along*flow.x+vec2(-along.y,along.x)*flow.y;
				seen.xy+=put;
				vec3 at=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz;
				state=vec4(tau,at.y-from.y,age,wide);
				if(drop) flow=put/size.y;
				else{
					flow+=r.wx*8.;
					// It lies in the plane of the picture, so its way across picks the axis. The pattern
					// flies with the middle of the throw.
					vec3 still=at-fly(begin,kick,left,open,girth,age,.45,0.,1.)+begin-vec3(64.*floor(from.x/64.),from.y,64.*floor(from.z/64.));
					at_pattern=vec2(abs(INV_VIEW_MATRIX[0].z)>abs(INV_VIEW_MATRIX[0].x) ? still.z : still.x,still.y);
				}
				NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.)+vec3(0.,0.,.8));
				tinted.rgb*=open_shade(p);
				VERTEX=seen;
			}
		}
	}
}

// The noise starts again every wave, so every wave also lies further along the flight than the
// one before, or the strings would stand in equal rows.
float strings(float along,vec2 across,float level){
	float m=exp2(floor(level));
	return mix(texture(cloud_cells,vec2(along*m,0.)+across,.6).r,texture(cloud_cells,vec2(along*m*2.+.37,0.)+across,.6).r,smoothstep(.3,.7,fract(level)));
}

// One layer of the drops of a cluster: how much one covers this point, and its tone. Each
// stays within its own cell, so while the cells are small they touch. No row of cells lines
// up with the next. A drop wider than a few pixels is clear inside and bright at its rim.
vec2 drops(vec2 p,vec2 cell,float wide,float dense,float pixel,float salt){
	vec2 g=p/cell;
	g.x+=chance(vec2(floor(g.y),salt));
	vec2 id=floor(g);
	float c=chance(id+salt),lot=fract(c*131.),d=fract(c*57.);
	wide*=.3+d*d*d;
	float drawn_wide=max(min(wide,.49*cell.y),.7*pixel),slack=max(0.,.5-drawn_wide/cell.y);
	vec2 off=(fract(g)-.5-(vec2(lot,fract(c*311.))*2.-1.)*slack)*cell.y;
	float r=length(off)/drawn_wide,edge=.5*pixel/drawn_wide,lens=smoothstep(2.5,6.,drawn_wide/pixel);
	float cover=smoothstep(1.+edge,1.-edge,r)*min(1.,1.5*wide*wide/(drawn_wide*drawn_wide))*step(c,dense);
	return vec2(cover*mix(1.,.55+.45*r*r,lens),lot-.5+lens*(.6*r*r-.5+step(length(off-vec2(.3,-.35)*drawn_wide),.25*drawn_wide)));
}

// Puts a colour with this cover on top of what is there.
vec4 over(vec4 under,vec3 c,float a){
	float all=a+under.a*(1.-a);
	return vec4((c*a+under.rgb*(under.a*(1.-a)))/max(all,1e-4),all);
}

void fragment(){
	float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),shine=0.,through=1.;
	// Clear water is blue-green where it is thick, and white where it breaks up or mirrors the
	// sky. Water full of silt stays brown and hides more.
	float clear=tinted.w;
	vec3 silt=tinted.rgb*mix(vec3(.85),tinted.rgb/max(tinted.g,1e-3),.85);
	vec3 deep=mix(silt*.6,tinted.rgb*vec3(.22,.46,.52),clear),foam=mix(silt*1.1,vec3(.72,.94,1.18)*max(tinted.b,tinted.g),.85*clear);
	vec4 look=vec4(deep,0.);
	if(kind==FILM){
		// Ridges run along the flight, though never quite side by side. Torn, they are the strings.
		float high=at_pattern.x,y=at_pattern.y,age=state.z,level=log2(max(.05,state.w)*1.6);
		y+=high*(.20*sin(y*TAU*.25)+.07*sin(y*TAU*.625+2.));
		float torn=1.05*smoothstep(.02,.32,age)+.75*smoothstep(corner.x-.35,corner.x+.2,high)+smoothstep(.75,.94,high)+.9*smoothstep(.04,.20,age)*smoothstep(.45,0.,state.y);
		if(torn>1.45) discard;
		float ridge=strings(high*.55+.2,y*vec2(.875,2.25),level),fine=strings(high*4.5,y*vec2(3.25,8.5),level),hole=field(vec2(high*.6+.25*y,y*.625+.12*ridge));
		float hold=mix(.65*hole+.30*ridge+.05*fine,.17*hole+.36*ridge+.47*fine,min(1.,torn))-mix(.05,.60,torn);
		float edge=max(fwidth(hold),1e-4),cover=smoothstep(-edge,edge,hold);
		float inside=max(0.,hold)/edge*pixel,rim=(1.-smoothstep(0.,.006+pixel,inside))*smoothstep(.05,.3,torn);
		// Its slope across the ridges. Read from the next pixels it would be the same for each
		// block of four, and thin strings would turn into rows of beads.
		float next=y+max(.003,.7*fwidth(y)),slope=(.07*(strings(high*.55+.2,next*vec2(.875,2.25),level)-ridge)+.012*(strings(high*4.5,next*vec2(3.25,8.5),level)-fine))/(next-y);
		vec3 X=dFdx(VERTEX),Y=dFdy(VERTEX),n=normalize(NORMAL);
		if(dot(n,VIEW)<0.) n=-n;
		vec3 a=cross(Y,n),b=cross(n,X);
		float det=dot(X,a);
		n=unit(abs(det)*n-sign(det)*slope*(dFdx(y)*a+dFdy(y)*b),n);
		float facing=abs(dot(n,VIEW));
		vec3 mirror=mat3(INV_VIEW_MATRIX)*reflect(-VIEW,n),bent=mat3(INV_VIEW_MATRIX)*normalize(-VIEW-.4*(n-VIEW*dot(n,VIEW)));
		shine=pow(max(0.,dot(mirror,key_ray)),160.)+.5*pow(max(0.,dot(bent,key_ray)),60.);
		look=over(look,deep,.05+.5*(1.-exp(-state.x*ridge*mix(4.,1.,clear))));
		look=over(look,foam,(.04+.5*smoothstep(.25,.8,mirror.y)+.46*pow(1.-facing,3.))*smoothstep(-.1,.3,mirror.y));
		look=over(look,foam,max(.5*rim,.55*min(1.,torn)*smoothstep(.48,.64,ridge)));
		look=over(look,foam,min(1.,shine));
		// Seen from its edge it would be a hard line.
		look.a*=cover*(1.-smoothstep(.20,.48,age))*smoothstep(.02,.16,abs(dot(normalize(NORMAL),VIEW)));
	}
	else if(kind==CLUSTER){
		float rim=dot(corner,corner),old=smoothstep(.03,.18,state.z);
		if(rim>1.) discard;
		// What has flown for a while is torn on every side.
		vec2 shape=corner*.21+cells.z*vec2(.37,.61);
		float ragged=field(shape)*.62+field(shape*2.7)*.38;
		rim=max(rim+2.6*old*(.50-ragged),smoothstep(.55,1.,rim)*old);
		// The whole throw has thick and thin places. Where it is thin no drops fly.
		float large=field(at_pattern*vec2(.8,1.)),lump=field(at_pattern*vec2(2.4,2.9)+.37);
		float dense=min(1.,state.x*1.5*smoothstep(.34,.60,.5*large+.5*lump+.22*(state.x-.7)+.25*smoothstep(.25,.0,state.z)))*clamp(1.3-1.3*rim-1.4*(.55-lump),0.,1.);
		vec2 one=drops(flow,cells.xy,.010,dense,pixel,cells.z),two=drops(flow+.37*cells.xy,cells.xy*2.1,.015,dense*.7,pixel,cells.z+41.);
		float tone=two.x>.5 ? two.y : one.y,sun=clamp(state.w+.08*dot(normalize(NORMAL),mat3(VIEW_MATRIX)*key_ray)+.45*tone+.5*(lump-.5),0.,1.);
		vec3 snow=mix(silt,vec3(1.02,1.06,1.10)*max(tinted.b,tinted.g),clear);
		// Just behind the tire the drops still stand so close that they hide what is behind them.
		float full=max(one.x,two.x),packed=.94*smoothstep(.55,.95,dense)*smoothstep(.62,.18,state.z);
		sun-=.22*(1.-full);
		look=vec4(snow*mix(mix(vec3(.42),vec3(.31,.42,.53),clear),vec3(1.),max(sun,0.)),1.-(1.-one.x)*(1.-two.x)*(1.-packed));
		through=mix(.2,.6,clear)*(1.-dense);
	}
	else if(kind==DROP){
		float r=length(corner);
		if(r>1.) discard;
		// Close up it is a lens: the sky stands at its foot, and the rim is dark.
		float lens=smoothstep(1.5,4.,state.w),sky=smoothstep(.35,-.45,flow.y);
		shine=smoothstep(.45,.15,distance(flow,(mat3(VIEW_MATRIX)*key_ray).xy*.5));
		look=over(look,mix(foam,mix(deep,foam,sky),lens),mix(1.,.30+.55*sky+.4*smoothstep(.6,.95,r),lens));
		look=over(look,foam,shine);
		look.a*=state.x*min(1.,2.5*(1.-r));
	}
	else{
		float rim=dot(corner,corner);
		if(rim>.9) discard;
		float large=field(at_pattern*vec2(.75,.9)),lump=field(at_pattern*vec2(2.1,2.6)+.37);
		float thick=state.x*(1.-rim)*(1.-rim)*smoothstep(.36,.62,.6*large+.4*lump+.08*(1.-rim));
		if(thick<.015) discard;
		// Fine drops, each about a pixel wide.
		float cell=exp2(ceil(log2(4.*pixel)));
		vec2 streak=vec2(state.w,1.),g=flow/(cell*streak),id=floor(g);
		float c=chance(id),size=fract(c*57.),big=mix(.3,1.2,size*size),fill=1.-exp(-thick);
		vec2 put=(vec2(chance(id+7.3),chance(id+3.1))-.5)*max(0.,1.-2.5*pixel/cell);
		look=over(look,foam,.35*fill);
		look=over(look,foam,(1.-smoothstep(big-.4,big+.4,length(fract(g)-.5-put)*cell/pixel))*step(c,.6*pow(fill,.8))*(.3+.7*size));
		through=1.-.7*fill;
	}
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	look.a*=clamp((VERTEX.z-ground.z/ground.w)/.10,0.,1.)*smoothstep(-.05,.10,state.y);
	// An eye that follows looks through what flies between it and its machine. What a tire
	// throws out behind it only gives way before the rider.
	bool behind=kind==CLUSTER;
	vec3 body=(VIEW_MATRIX*vec4(body_ball.xyz+vec3(0.,behind ? .45 : 0.,0.),1.)).xyz,ray=-VIEW;
	vec2 ahead=normalize((mat3(INV_VIEW_MATRIX)*ray).xz+vec2(1e-4));
	look.a*=1.-.92*smoothstep(.55,.88,-dot(ahead,axis))*smoothstep(behind ? 1. : 1.7,behind ? .5 : .7,length(cross(ray,body))/body_ball.w)*smoothstep(0.,.8,VERTEX.z-body.z)*smoothstep(12.,8.,-body.z);
	ALBEDO=look.rgb;
	ALPHA=look.a;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(through,shine,0.);
}

void light(){
	// Drops send most of the light on almost straight ahead, so spray is brightest against the sun.
	float ahead=max(0.,dot(-VIEW,LIGHT)),facing=.60+.40*dot(NORMAL,LIGHT);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*((facing+BACKLIGHT.r*(1.5*pow(ahead,6.)+3.*pow(ahead,40.)))/PI);
	if(LIGHT_IS_DIRECTIONAL) SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*BACKLIGHT.g*1.5;
}
