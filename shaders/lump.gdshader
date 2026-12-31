shader_type spatial;
render_mode cull_back, skip_vertex_transform;
// The solid pieces in the plume of a tire: crumbs of soil, or mud drawn out into beads
// and strings. They fly with the strip that they belong to, so nothing more is sent.
// VERTEX is a point on a ball. UV.x is the turn of the piece when little is thrown, UV2
// a chance and whether it is a large one. See WheelSpray.Lumps.cs.
#include "res://shaders/roost.gdshaderinc"
varying vec3 pigment;
varying vec3 grain_at;
varying vec2 finish; // How wet it shines, and how open to the sky it is

vec4 chances(float n){
	vec4 p=fract(n*vec4(.1031,.1030,.0973,.1099));
	p+=dot(p,p.wzxy+33.33);
	return fract((p.xxyz+p.yzzw)*p.zywx);
}
vec3 turned(vec3 v,vec3 pin,float a){return v*cos(a)+cross(pin,v)*sin(a)+pin*(dot(pin,v)*(1.-cos(a)));}

void vertex(){
	vec2 look=ends(INSTANCE_CUSTOM.y),coat=ends(abs(INSTANCE_CUSTOM.w)),amount=ends(COLOR.w)*4.;
	float grain=look.x*.02,crumbly=smoothstep(.002,.0065,grain),goo=smoothstep(.12,.6,look.y),large=UV2.y;
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// Mud holds together, so it leaves in fewer and larger pieces.
	float water=max(0.,2.*coat.x-1.),share=crumbly*mix(mix(1.,mix(.5,1.,large),goo),1.-large,water);
	float mass=mix(amount.x,amount.y,r.x);
	// Most of the pieces are not needed when little is thrown.
	if(UV.x>=mass*share) VERTEX=vec3(0.);
	else{
		float size=mix(mix(.0026,.0105,s.x*s.x),mix(.0070,.0200,s.x*s.x*s.x),large)*clamp(grain*130.,.8,1.15)*mix(1.,1.45,goo*large);
		vec2 step_pulse=ends(MODEL_MATRIX[3].y)*vec2(.1,4.),pulse_turn=ends(MODEL_MATRIX[3].z);
		float turn=pulse_turn.y*TAU,age=max(0.,MODEL_MATRIX[3].x-r.x*step_pulse.x);
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		// Most fly in the middle, a few go far out on their own.
		float side=2.*r.z-1.,high=mix(r.y,.05+.75*r.y,large);
		side*=.65+1.5*side*side*s.y;
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,r.x)*mix(.74,1.18,s.z);
		vec2 open=ends(INSTANCE_CUSTOM.x)*vec2(8.,PI);
		vec3 at=mix(from,to,r.x);
		vec3 p=fly(at,kick,left,open,coat.y,age,high,side,1.);
		p+=(s.wyx-.5)*vec3(.5,.35,.5)*age;
		// An eye that follows the machine looks through its plume at the way ahead. Pieces close
		// to it would fly in its face, so they shrink, and few stay in the middle of the view.
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye),behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4))));
		size*=mix(smoothstep(.4,.8,away),smoothstep(.9,2.9,away),behind);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		vec2 angle=seen.xy/max(.05,-seen.z);
		share*=1.-.80*behind*smoothstep(-.20,.03,angle.y)*(1.-smoothstep(.10,.46,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		float pixel=away*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
		if(UV.x>=mass*share || size<.32*pixel) VERTEX=vec3(0.);
		else{
			vec3 v=VERTEX,n=NORMAL;
			// No two pieces have the same shape.
			vec3 q=v*2.3+r.xyz*9.;
			float knob=sin(q.x+1.7*q.y)*sin(q.y*1.3+q.z)+.6*sin(q.z*2.1-q.x*1.4);
			v*=1.+mix(.34,.16,goo)*knob;
			v*=mix(vec3(1.),vec3(.75,.95,1.25),r.w);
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
			vec3 way=launch(kick,left,open.x,high,side)*exp(-slowed(high,1.)*age);
			way.y-=9.81*age;
			vec3 z=normalize(way+vec3(1e-5)),x=normalize(cross(vec3(0.,1.,0.),z)+vec3(1e-5)),y=cross(z,x);
			v=x*v.x+y*v.y+z*v.z;
			n=x*n.x+y*n.y+z*n.z;
			grain_at=VERTEX*size*(1.+pull)*mix(520.,150.,goo)+r.xyz*20.;
			float wet=min(1.,2.*coat.x),tone=mix(.72,1.18,s.z);
			pigment=unpack(INSTANCE_CUSTOM.z)*tone*mix(1.,.62,smoothstep(.08,.6,wet)*(1.-water))*open_shade(p);
			// Pieces inside the plume get little of the sky.
			float crowd=min(1.,mass*exp(-3.5*age))*(1.-.55*high)*(1.-.6*min(1.,abs(side)))*(1.-water);
			// From afar the highlights would be single bright dots.
			finish=vec2(goo*smoothstep(.35,.8,wet)*mix(.55,1.,large)*mix(1.,.25,smoothstep(.002,.009,pixel)),1.-.72*crowd);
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
	ROUGHNESS=mix(1.,.24,finish.x);
	SPECULAR=mix(.08,.55,finish.x);
	BACKLIGHT=pigment*.20;
}
