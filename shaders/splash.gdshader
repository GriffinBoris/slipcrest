shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx, shadows_disabled;
// Water that a tire throws: patches of torn water that face the eye, so a throw looks the
// same from every side, and single drops around them. They fly like the soil in
// roost.gdshader. A patch grows on its way and tears into drops. Some drops hang behind
// each other like beads. VERTEX is a corner. UV is its turn when little is thrown and the
// place in its row, UV2 a chance and 1 for a single drop. See WheelSpray.Water.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec2 corner;
// How much of it the eye looks through, metres over the water that it left, how open to
// the sky it lies and how far it has come apart, or -1 for a single drop.
varying vec4 state;
// Metres in a pattern that belongs to the whole throw and flies with its middle. So all
// patches share the same large holes and make one body. Each has fine drops of its own.
varying vec2 at_pattern;
varying flat vec2 own;
varying vec2 flow; // Metres in the patch, along its flight and across
varying vec3 tinted;

void vertex(){
	vec2 amount=ends(COLOR.w)*4.;
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float lot=fract(from.x*3.7+from.z*5.3),id=UV2.x*157.+lot*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	bool drop=UV2.y>.5;
	// Beads differ in size but share the rest, apart from a little of the height.
	float bead=drop ? chances(id*3.1+UV.y*53.).x : 0.;
	float mass=mix(amount.x,amount.y,r.x);
	if(UV.x>=mass*1.6) VERTEX=vec3(0.);
	else{
		float step=ends(MODEL_MATRIX[3].y).x*.1,turn=ends(MODEL_MATRIX[3].z).y*TAU,age=max(0.,MODEL_MATRIX[3].x-r.x*step);
		float girth=ends(abs(INSTANCE_CUSTOM.w)).y;
		vec2 open=ends(INSTANCE_CUSTOM.x)*vec2(8.,PI);
		vec3 left=vec3(cos(turn),0.,-sin(turn)),begin=mix(from,to,r.x);
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,r.x),own_kick=kick*(drop ? mix(.74,1.30,s.z*s.z)+.05*UV.y : mix(.80,1.12,s.z));
		// Every strip spreads its patches over the whole height, or gaps would show, but most
		// leave in the middle. The lugs throw a steep tail, a tire that parts the water a
		// flat fan. Drops also fly beside it.
		float share=fract(UV.x+lot+.08*r.y),side=(r.z+s.y-1.)*(drop ? 1.7 : 1.);
		float high=share<.5 ? sqrt(.5*share) : 1.-sqrt(.5-.5*share);
		if(open.y<1.5) high=.25+.75*high;
		if(drop) high=clamp(high+(UV.y-.5)*mix(.03,.16,r.w)+.02*(bead-.5),0.,1.);
		vec3 p=fly(begin,own_kick,left,open,girth,age,high,side,1.);
		vec3 core=fly(begin,kick,left,open,girth,age,.45,0.,1.);
		vec3 way=launch(own_kick,left,open.x,high,side)*exp(-slowed(high,1.)*age);
		way.y-=9.81*age;
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,pace=mat3(VIEW_MATRIX)*way;
		vec2 size,along=normalize(pace.xy+vec2(1e-4));
		// The outside of a throw flies apart first.
		float stray=clamp(abs(side)*.8+max(0.,high-.5)*1.1,0.,1.),tau;
		if(drop){
			// It is a streak as long as it flies in 1/250 s, and never thinner than a pixel.
			float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),wide=mix(.0014,.0062,bead*bead*bead);
			size=vec2(.002*length(pace.xy),0.)+max(wide,.6*pixel);
			tau=min(1.,wide/(.6*pixel))*smoothstep(.02,.12,age)*(1.-smoothstep(1.5,2.,age));
		}
		else{
			float grown=(.035+.09*s.w*s.w)*(1.+4.4*age)+(.040+.050*stray)*length(way)*min(age,.5);
			// It is drawn out along its flight.
			// At the top of its way it still hangs in the strings that it was thrown in.
			vec2 drawn_out=(VIEW_MATRIX*vec4(way+.35*own_kick,0.)).xy;
			along=normalize(drawn_out+vec2(1e-4));
			size=grown*mix(1.,.8,stray)*vec2(1.+min(1.8,(.14+.36*r.w)*length(drawn_out)),mix(1.,.72,r.w));
			// A fast tire hits more water.
			tau=3.*min(mass,2.5)*max(step,distance(from,to)/12.)/(grown*grown+.008)*(1.-.58*stray);
			// Only what stands before the way ahead of an eye that follows has to give way.
			vec3 eye=p-CAMERA_POSITION_WORLD;
			vec2 angle=seen.xy/max(.05,-seen.z);
			float behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4))));
			tau*=1.-.80*behind*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)))*(1.-smoothstep(6.5,10.,length(eye)))*(1.-smoothstep(.9,1.6,age));
		}
		tau*=smoothstep(.7,2.4,-seen.z);
		corner=VERTEX.xy;
		seen.xy+=along*(corner.x*size.x)+vec2(-along.y,along.x)*(corner.y*size.y);
		vec3 at=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz,off=at-core;
		float above=at.y-from.y;
		state=vec4(tau,above,clamp(.16+.75*off.y+.28*above+.6*length(off.xz),0.,1.),drop ? -1. : smoothstep(.04,.40+.10*min(mass,3.),age+.35*(stray-.35)*min(1.,age*6.)));
		// Foam whitens clear water more than brown.
		vec3 stain=unpack(INSTANCE_CUSTOM.z);
		tinted=mix(stain,vec3(1.),.02+.53*smoothstep(.42,.78,stain.g))*open_shade(p);
		// The patches lie in the plane of the picture, so its way across picks the axis.
		vec3 still=off+begin-vec3(64.*floor(from.x/64.),from.y,64.*floor(from.z/64.));
		at_pattern=vec2(abs(INV_VIEW_MATRIX[0].z)>abs(INV_VIEW_MATRIX[0].x) ? still.z : still.x,still.y);
		own=r.wx*5.;
		flow=corner*size;
		// It is lit as a part of the whole throw.
		NORMAL=normalize(mat3(VIEW_MATRIX)*(off*1.6+vec3(0.,.35,0.))+vec3(0.,0.,.25));
		VERTEX=seen;
		if(tau<.004 || p.y-from.y<-.12-size.y || seen.z>-.5) VERTEX=vec3(0.);
	}
}

void fragment(){
	float rim=length(corner),loose=state.w,fill=.5,white=1.,inside=1.;
	if(rim>1.) discard;
	if(loose<0.) ALPHA=state.x*min(1.,2.5*(1.-rim))*smoothstep(-.03,.03,state.y);
	else{
		float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
		vec2 q=at_pattern;
		float large=field(q*vec2(.90625,1.1)),lump=field(q*vec2(2.609375,3.1)+.37),fine=field((q+own)*7.7);
		// What comes apart is drawn out along its flight: clumps, strings, then fine drops.
		float string=field((flow+own)*vec2(1.3,4.3)),mist=field((flow-own)*vec2(5.1,13.));
		float over=mix(.55*large+.30*lump+.15*fine,.18*large+.22*lump+.36*string+.24*mist,loose);
		// Whole at first, then holes, strings and drops. No patch may show its own outline.
		// The looser it is, the more gently it thins out from its middle.
		float body=1.-rim*rim,thick=state.x/(1.+.7*loose*state.x);
		body*=mix(1.,body,loose);
		fill=1.-exp(-1.4*thick*body*smoothstep(1.05,mix(.40,.15,loose),rim+.9*(large-.5)+.8*(lump-.5)+1.1*(string-.5)));
		fill*=1.-.35*loose;
		over-=mix(.74,.30,fill);
		float edge=max(fwidth(over),mix(.01,.075,loose)),skin=smoothstep(.0,.16,over);
		white=clamp(.25+.75*loose+.35*skin-.25*(1.-fill),0.,1.);
		float piece=smoothstep(-edge,edge,over)*mix(.35+.35*(1.-skin),.92,white);
		// What is smaller than a pixel hangs between the pieces as a pale haze.
		float haze=fill*fill*(.10+.26*loose+.45*smoothstep(.005,.025,pixel))*smoothstep(-.30,.05,over)*smoothstep(1.,.5,rim);
		float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
		vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
		ALPHA=max(piece,haze)*smoothstep(0.,.25,state.x)*clamp((VERTEX.z-behind.z/behind.w)/.15,0.,1.)*smoothstep(-.05,.20,state.y+.35*(lump-.5));
		// Inside a thick throw little light is left, and that is blue.
		inside=clamp(state.z+1.1*(lump-.5)+(large-.5)+.6*(fine-.5),0.,1.);
	}
	ALBEDO=mix(vec3(.33,.42,.46),mix(vec3(.46,.55,.62),vec3(.89,.90,.91),inside),white)*tinted;
	AO=mix(.6,1.,inside);
	ROUGHNESS=mix(.15,.9,white);
	SPECULAR=.4;
	BACKLIGHT=vec3(1.-.8*fill,inside,0.);
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	float facing=clamp(.55+.45*dot(NORMAL,LIGHT),0.,1.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*((facing*(.45+.55*BACKLIGHT.g)+through*BACKLIGHT.r)/PI)*ATTENUATION;
}
