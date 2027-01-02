shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,specular_disabled,vertex_lighting,shadows_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// The jet of a blowhole: puffs thrown up by one push of the swell. Each follows
// its own arc from the age of the push alone, so a replay shows the same water.
uniform float since;
uniform float force;
varying vec4 drop;
varying vec3 light_at;

void vertex(){
	float id=float(INSTANCE_ID);
	vec3 rand=fract((id+1.)*vec3(.61803399,.754877,.569840));
	// The first water leaves fastest. What follows only surges over the lip.
	float start=1.5*rand.x*rand.x;
	float time=since-start;
	float speed=force*(15.5-8.5*rand.x)*(.72+.42*rand.y);
	float turn=6.2832*rand.z;
	vec2 out_=vec2(cos(turn),sin(turn))*(.25+1.25*rand.y*rand.y)*(.5+force);
	// Air slows the fine water, and the wind takes it along.
	float slow=(1.-exp(-.55*time))/.55;
	vec3 at=vec3(out_.x*slow+.35*cos(turn),speed*slow-4.6*time*time,out_.y*slow+.35*sin(turn))+vec3(.55,0.,.25)*time*time*.5;
	float life=2.1*speed/9.8+.4;
	float alive=smoothstep(0.,.10,time)*(1.-smoothstep(life*.65,life,time))*step(0.,at.y+.6);
	float size=.86*(.42+.80*time)*(.6+.8*rand.y)*(.6+.5*force);
	vec3 base=(MODEL_MATRIX*vec4(at,1.)).xyz;
	light_at=open_shade(base);
	// Rising water is drawn out along its way.
	float long_=1.+.12*max(0.,speed*exp(-.55*time)-9.2*time);
	vec3 up=INV_VIEW_MATRIX[1].xyz,side=INV_VIEW_MATRIX[0].xyz;
	vec3 rise=unit(mix(up,vec3(0.,1.,0.),.85),vec3(0.,1.,0.));
	vec3 place=base+side*VERTEX.x*size+rise*VERTEX.y*size*long_;
	if(alive<=.002||force<=.02)place=base;
	MODELVIEW_MATRIX=VIEW_MATRIX;
	VERTEX=place;
	// Lit by the vertex: the spray is as bright as something that faces the sky and the eye.
	NORMAL=unit(vec3(0.,1.,0.)+.6*unit(INV_VIEW_MATRIX[3].xyz-base,vec3(0.)),vec3(0.,1.,0.));
	drop=vec4(rand.xy,time,alive*(.88-.40*rand.x)*smoothstep(0.,.25,force));
}

void fragment(){
	// The rim of a whole puff would be empty and still cost its pixels.
	vec2 q=.86*(2.*UV-1.);
	vec2 xy=drop.xy+.16*q-vec2(0.,.05*drop.z);
	float turn=texture(cloud_cells,xy).r-.5;
	float air=texture(cloud_cells,xy*7.3+.4*turn).r-.5;
	float body=1.-length(q)+.95*turn+1.1*air;
	// Nothing may reach the edge of the quad.
	ALPHA=clamp(drop.w,0.,1.)*smoothstep(.15,1.15,body)*(1.-smoothstep(.62,1.,length(q)));
	// Thick water shades itself, spray and rims are bright.
	ALBEDO=vec3(.86,.90,.92)*bounded(light_at)*clamp(.86+.75*air-.22*q.y,.45,1.1);
	ROUGHNESS=1.;
}
