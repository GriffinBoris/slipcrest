shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,specular_disabled,vertex_lighting,shadows_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
// The water of a vent. Every puff leaves the ground with the push of that moment and flies
// its own arc, so a replay shows the same water. The machines feel these numbers in Geyser.cs.
uniform float since; // Seconds since the outbreak, negative before it
uniform float high;
uniform float wide;
uniform float lasts;
varying vec4 drop;
varying vec3 light_at;

float spurt(float t,float long_){ return t>0.&&t<long_?sin(PI*t/long_):0.; }
float push_at(float t){
	float main_=smoothstep(0.,1.4,t)*(1.-smoothstep(.6*lasts,lasts,t))*(.93+.07*sin(3.7*t));
	return max(main_,max(.34*spurt(t+9.5,1.8),.5*spurt(t+4.6,2.)));
}
void vertex(){
	float id=float(INSTANCE_ID);
	vec3 rand=fract((id+1.)*vec3(.61803399,.754877,.569840));
	float most=sqrt(19.62*high),again=2.*most/9.81+.4;
	float age=mod(since-rand.x*again,again),turn_=floor((since-rand.x*again)/again);
	rand=fract(rand+turn_*vec3(.754877,.569840,.618034));
	float push=push_at(since-age);
	// The middle goes up whole. What tears off its rim is slower and flies wider.
	float torn=rand.y*rand.y,speed=push*most*(1.-.55*torn);
	float turn=6.2832*rand.z,out_=wide*(.25+.5*torn)+(.2+1.7*torn)*.034*high*age;
	vec2 wind=wind_here(MODEL_MATRIX[3].xz);
	vec3 at=vec3(cos(turn)*out_,speed*age-4.905*age*age,sin(turn)*out_);
	at.xz+=wind*(.12+.5*torn)*age*age;
	float left=max(0.,speed-9.81*age);
	float alive=smoothstep(0.,.06,age)*smoothstep(-.4,.6,at.y)*step(.05,push)*(1.-smoothstep(1.7,2.3,age*9.81/max(speed,.1)));
	// Whoever is in it sees through it: of three puffs two are gone there, the third is faint.
	float inside=1.-smoothstep(5.,14.,distance(INV_VIEW_MATRIX[3].xz,MODEL_MATRIX[3].xz));
	alive*=INSTANCE_ID%3==0?1.-.7*inside:1.-smoothstep(0.,.6,inside);
	float size=(.5*wide+.021*high*age)*(.65+.7*rand.y);
	vec3 base=(MODEL_MATRIX*vec4(at,1.)).xyz;
	light_at=open_shade(base);
	vec3 up=INV_VIEW_MATRIX[1].xyz,side=INV_VIEW_MATRIX[0].xyz;
	vec3 rise=normalize(mix(up,vec3(0.,1.,0.),.85));
	vec3 place=base+side*VERTEX.x*size+rise*VERTEX.y*size*(1.+.11*left);
	if(alive<=.002)place=base;
	MODELVIEW_MATRIX=VIEW_MATRIX;
	VERTEX=place;
	// A cloud of drops is about as bright from every side, and brighter against the sun.
	vec3 look=normalize(base-INV_VIEW_MATRIX[3].xyz);
	light_at*=.74+.32*pow(max(0.,dot(look,key_ray)),3.);
	light_at*=mix(.62,1.06,fract(7.*rand.x));
	NORMAL=normalize(vec3(0.,.5,0.)+key_ray);
	// Higher up there is more air in it, and one makes out who flies there.
	float thin=mix(1.,.2,smoothstep(.1,.5,at.y/high));
	drop=vec4(rand.xy,age,alive*(.85-.38*torn)*thin);
}
void fragment(){
	vec2 q=.86*(2.*UV-1.);
	vec2 xy=drop.xy+.17*q+vec2(0.,.12*drop.z);
	float turn=texture(cloud_cells,xy).r-.5;
	float air=texture(cloud_cells,xy*7.3+.4*turn).r-.5;
	float body=1.-length(q)+.95*turn+1.1*air;
	ALPHA=drop.w*smoothstep(.15,1.05,body)*(1.-smoothstep(.62,1.,length(q)));
	ALBEDO=vec3(.95,.97,.98)*light_at*clamp(.88+1.15*air+.5*turn-.22*q.y,.42,1.12);
	ROUGHNESS=1.;
}
