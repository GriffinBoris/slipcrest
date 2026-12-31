shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, skip_vertex_transform;
// The solid pieces in the plume of a tire: crumbs of soil, or mud drawn out into beads
// and strings. They fly with the strip that they belong to, so nothing more is sent.
// VERTEX is a point on a ball. UV.x is the turn of the piece when little is thrown and UV.y
// marks a chip, UV2 a chance and whether it is a large one. See WheelSpray.Lumps.cs.
#include "res://shaders/roost.gdshaderinc"
varying vec3 pigment;
varying vec3 grain_at;
varying vec3 finish; // How wet it shines, how open to the sky it is and whether it is stone

vec3 turned(vec3 v,vec3 pin,float a){return v*cos(a)+cross(pin,v)*sin(a)+pin*(dot(pin,v)*(1.-cos(a)));}

void vertex(){
	vec4 look=quarters(INSTANCE_CUSTOM.y);
	vec2 coat=ends(abs(INSTANCE_CUSTOM.w)),amount=ends(COLOR.w)*MOST;
	float grain=look.x*.02,crumbly=smoothstep(.002,.0065,grain),goo=smoothstep(.12,.6,look.y),large=UV2.y,chip=UV.y,hard=look.w;
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// Mud holds together, so it leaves in fewer and larger pieces.
	float share=crumbly*mix(1.,mix(.5,1.,large),goo);
	float mass=mix(amount.x,amount.y,r.x);
	// Most of the pieces are not needed when little is thrown.
	if(UV.x>=mass*share) VERTEX=vec3(0.);
	else{
		// Few are large and most are small.
		float rare=s.x*s.x*s.x;
		float size=mix(mix(mix(.0024,.0100,s.x*s.x),mix(.0011,.0032,s.x),chip),.0065+.0135*rare+.0130*rare*rare*rare,large)*clamp(grain*130.,.8,1.15)*mix(1.,1.4,goo*(1.-chip));
		vec2 step_pulse=ends(MODEL_MATRIX[3].y)*vec2(.1,4.),pulse_turn=ends(MODEL_MATRIX[3].z);
		float turn=pulse_turn.y*TAU,age=max(0.,MODEL_MATRIX[3].x-r.x*step_pulse.x);
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		// Most fly in the middle, a few go far out on their own.
		float side=2.*r.z-1.,high=mix(mix(r.y,r.y*r.y,.45),.04+.70*r.y,large);
		side*=.65+1.5*side*side*s.y;
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,r.x)*mix(.74,1.18,s.z);
		vec3 opens=opening(INSTANCE_CUSTOM.x);
		vec2 open=vec2(mix(opens.x,opens.y,r.x),opens.z);
		vec3 at=mix(from,to,r.x);
		// The air holds up what is small.
		float weight=mix(mix(.72,.30,chip),1.,large);
		vec3 p=fly(at,kick,left,open,coat.y,age,high,side,weight);
		p+=(s.wyx-.5)*vec3(.5,.35,.5)*age;
		// An eye that follows the machine looks through its plume at the way ahead. Pieces close
		// to it would fly in its face, so they shrink, and few stay in the middle of the view.
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye),behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4))));
		size*=mix(smoothstep(.4,.8,away),smoothstep(.8,2.3,away),behind);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		vec2 angle=seen.xy/max(.05,-seen.z);
		share*=1.-.80*behind*smoothstep(-.20,.03,angle.y)*(1.-smoothstep(.07,.34,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		float pixel=away*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
		if(UV.x>=mass*share || size<.32*pixel) VERTEX=vec3(0.);
		else{
			vec3 v=VERTEX,n=NORMAL;
			// No two pieces have the same shape.
			vec3 q=v*2.3+r.xyz*9.;
			float knob=sin(q.x+1.7*q.y)*sin(q.y*1.3+q.z)+.6*sin(q.z*2.1-q.x*1.4);
			v*=1.+mix(.34,.16,max(goo,.6*hard))*knob;
			v*=mix(vec3(1.),vec3(.75,.95,1.25),r.w);
			// Crust breaks into plates, and clinker into slabs.
			vec3 plate=mix(vec3(1.),vec3(1.45,1.15,.24),look.z);
			v*=plate;
			n=normalize(n/plate);
			// Mud is drawn out along its flight. It thins to strings between beads and snaps.
			float pull=goo*mix(.45,1.,large)*(.5+2.9*s.w*s.w*smoothstep(.0,.30,age));
			float bead=abs(sin(v.z*(1.3+1.5*pull)+id*3.))*(.75+.45*sin(v.z*2.1+id*5.));
			v.xy*=mix(1.,.20+1.05*bead,min(1.,.6*pull));
			v.xy+=vec2(sin(v.z*2.6+id),cos(v.z*3.1+id*2.))*.20*pull;
			v.z*=1.+pull;
			n=normalize(n*vec3(1.+pull,1.+pull,1.));
			float spin=(id+age*mix(6.,26.,s.y))*(1.-goo);
			vec3 pin=normalize(r.xyz-.5+vec3(1e-3));
			v=turned(v,pin,spin);
			n=turned(n,pin,spin);
			vec3 way=launch(kick,left,open,high,side)*exp(-slowed(kick,high,weight)*age);
			way.y-=9.81*age;
			vec3 z=normalize(way+vec3(1e-5)),x=normalize(cross(vec3(0.,1.,0.),z)+vec3(1e-5)),y=cross(z,x);
			v=x*v.x+y*v.y+z*v.z;
			n=x*n.x+y*n.y+z*n.z;
			grain_at=VERTEX*size*(1.+pull)*mix(520.,150.,goo)+r.xyz*20.;
			float wet=min(1.,2.*coat.x),tone=mix(.72,1.18,s.z)*mix(1.,mix(.55,1.35,r.x),hard);
			pigment=unpack(INSTANCE_CUSTOM.z)*tone*mix(1.,mix(.62,.80,goo),smoothstep(.08,.6,wet))*open_shade(p);
			// Pieces inside the plume get little of the sky.
			float crowd=min(1.,mass*exp(-3.5*age))*(1.-.55*high)*(1.-.6*min(1.,abs(side)));
			// From afar the highlights would be single bright dots.
			finish=vec3(goo*smoothstep(.35,.8,wet)*mix(.30,.85,large)*mix(1.,.25,smoothstep(.002,.009,pixel)),1.-.66*crowd,hard);
			VERTEX=(VIEW_MATRIX*vec4(p+v*size,1.)).xyz;
			NORMAL=normalize(mat3(VIEW_MATRIX)*n);
		}
	}
}

void fragment(){
	vec3 warp=sin(grain_at.zxy*.73+sin(grain_at.yzx*1.31));
	vec3 pits=sin(grain_at.yzx*1.7+2.*warp)*.6+sin(grain_at.zxy*4.3-1.7*warp.yzx)*.4;
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*(pits*mix(.42,.15,finish.x)));
	ALBEDO=pigment*(.82+.20*pits.x*pits.y)*mix(.55,1.,finish.y);
	AO=finish.y;
	AO_LIGHT_AFFECT=.55;
	ROUGHNESS=mix(mix(1.,.72,finish.z),.30,finish.x);
	SPECULAR=mix(mix(.08,.35,finish.z),.42,finish.x);
	// Drawn in one pass, without a depth pass before it. Its vertices are the cost.
	ALPHA=1.;
	BACKLIGHT=pigment*.30;
}
