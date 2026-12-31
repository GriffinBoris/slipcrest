shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,specular_disabled,vertex_lighting,shadows_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
// Steam over hot water. A puff climbs from its spot, swells, thins out and goes with the
// wind, which takes hold of it more the higher it gets.
uniform float clock;
uniform float boil; // How much the great vent stirs, from 0 to 1
varying vec4 puff;
varying vec3 light_at;

void vertex(){
	// How strong a spot is, how wide, and whether it belongs to the great vent.
	vec4 spot=INSTANCE_CUSTOM;
	vec3 rand=fract((float(INSTANCE_ID)+1.)*vec3(.61803399,.754877,.569840));
	float life=mix(6.,11.,rand.x),turns=clock/life+rand.y,age=fract(turns);
	rand=fract(rand+floor(turns)*vec3(.754877,.569840,.618034));
	float t=age*life,power=spot.x*(1.+1.6*spot.z*boil),turn=6.2832*rand.z;
	vec3 root=MODEL_MATRIX[3].xyz;
	root.xz+=vec2(cos(turn),sin(turn))*spot.y*sqrt(rand.x);
	vec2 push=wind_push(root.xz,SHRUBS);
	vec3 base=root+vec3(0.,1.15*sqrt(power)*(.7+.6*rand.y)*t*(1.-.35*age),0.);
	base.xz+=push*1.35*(t-1.7*(1.-exp(-t/1.7)));
	float size=(.55+.42*t)*(.7+.6*rand.x)*sqrt(power);
	light_at=open_shade(base);
	vec3 eye=INV_VIEW_MATRIX[3].xyz;
	// Whoever stands in it sees through it, and a wall of haze would cost the whole screen.
	float seen=smoothstep(1.5,9.,distance(eye,base));
	float dense=smoothstep(0.,.14,age)*(1.-age)*(1.-age)*(.35+.4*rand.y)*min(1.,.55+.45*power)*seen;
	vec3 place=base+INV_VIEW_MATRIX[0].xyz*VERTEX.x*size+INV_VIEW_MATRIX[1].xyz*VERTEX.y*size;
	if(dense<=.004)place=base;
	MODELVIEW_MATRIX=VIEW_MATRIX;
	VERTEX=place;
	light_at*=.8+.35*pow(max(0.,dot(normalize(base-eye),key_ray)),3.);
	NORMAL=normalize(vec3(0.,.5,0.)+key_ray);
	puff=vec4(rand.xy,t,dense);
}
void fragment(){
	vec2 q=.9*(2.*UV-1.);
	vec2 xy=puff.xy+.13*q-vec2(0.,.012*puff.z);
	float turn=texture(cloud_cells,xy).r-.5;
	float body=1.-length(q)+1.2*turn+.5*(texture(cloud_cells,xy*4.1+.3*turn).r-.5);
	ALPHA=puff.w*smoothstep(.05,1.1,body)*(1.-smoothstep(.6,1.,length(q)));
	ALBEDO=vec3(.90,.91,.92)*light_at;
	ROUGHNESS=1.;
}
