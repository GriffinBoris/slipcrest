shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
// Dry sand in the air. Every triangle is one grain that flies on its own by the rule of the
// strip it belongs to, a little faster, slower or more to the side than the others. So the
// plume has its shape from where its grains are, and nothing is drawn along their way.
// VERTEX is a corner, UV.x the turn of the grain when little is thrown and UV2.x a chance.
// See WheelSpray.Sheet.cs.
#include "res://shaders/roost.gdshaderinc"
// Metres across a common grain. It stands for a pinch of real ones.
const float ACROSS=.0034;
varying vec2 corner; // From the middle to 1
varying flat vec4 pigment; // The colour, and how much one grain hides
varying flat vec2 fine; // Pixels from its middle to its rim, and how much light gets to it

void vertex(){
	vec2 amount=ends(COLOR.w)*MOST;
	float sandy=1.-smoothstep(.002,.0065,quarters(INSTANCE_CUSTOM.y).x*.02);
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*977.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// It leaves up to a strip early or late, so no strip shows.
	float k=r.x*3.-1.,age=MODEL_MATRIX[3].x-k*passing(MODEL_MATRIX[3].y).x,mass=mix(amount.x,amount.y,clamp(k,0.,1.));
	// The thicker the throw, the more of its grains hide behind others.
	float many=sandy*(1.-exp(-.26*mass));
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	// Some fall out of the air early and a few stay to the end.
	if(UV.x<many && age>.0 && age<.55+1.5*s.y){
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,high=mix(r.y,r.y*r.y,.35),side=(r.z+r.w-1.)*1.2;
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,clamp(k,0.,1.))*(1.+.24*(s.x+s.z-1.));
		// The air stops a large one less.
		float large=s.w*s.w*s.w;
		vec3 p=fly(mix(from,to,k),kick,left,opening(INSTANCE_CUSTOM.x).yz,coating(INSTANCE_CUSTOM.w).z,age,high,side,.45*large);
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		// An eye that follows the machine looks through its plume at the way ahead.
		float behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4))));
		vec2 angle=seen.xy/max(.05,-seen.z);
		many*=1.-.80*behind*smoothstep(-.22,.02,angle.y)*(1.-smoothstep(.08,.38,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		// No grain is drawn smaller than a pixel. Farther away fewer of them stand for all, so
		// they hide as much as before.
		float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),across=ACROSS*mix(.7,1.9,large),shown=max(across,1.45*pixel);
		many*=min(1.,2.6*ACROSS*ACROSS/(shown*shown));
		if(UV.x<many && seen.z<-.5){
			fine.x=.5*shown/pixel;
			// Deep in the plume little light gets to a grain, and no two are turned alike.
			fine.y=exp(-.10*mass*exp(-6.*age))*mix(.3,1.,smoothstep(.0,.5,high));
			vec3 earth=unpack(INSTANCE_CUSTOM.z);
			pigment=vec4(earth*mix(vec3(.40,.36,.33),vec3(1.04,1.02,1.),fine.y)*mix(.60,1.5,s.z)*open_shade(p),
				.92*smoothstep(many,.8*many,UV.x)*smoothstep(.5,1.4,away));
			VERTEX=seen+vec3(corner*(.5*shown+.5*pixel),0.);
			corner*=1.+.5/fine.x;
		}
	}
	NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
}

void fragment(){
	float cover=clamp((1.-length(corner))*fine.x+.5,0.,1.);
	if(cover<.02) discard;
	ALBEDO=pigment.rgb;
	ALPHA=cover*pigment.a;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(fine.y);
}

// The same light as in roost.gdshader, so a grain that leaves the body keeps its colour.
void light(){
	float lit=.32+pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
	float reach=LIGHT_IS_DIRECTIONAL ? .14+.86*mix(ATTENUATION,sqrt(ATTENUATION),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*reach;
}
