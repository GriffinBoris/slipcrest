shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,specular_disabled,vertex_lighting;
// What falling water loses to the air and what it throws up where it lands. A piece leaves
// the edge, falls as the sheets do and, as spray, jumps again from the foot. The wind takes
// hold of it. The size of an instance is its place in the crowd, so no two are alike.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
uniform float clock; // Starts again every 1024 seconds
uniform float falls; // How long the water is in the air
uniform float pace; // Metres a second at the edge
uniform float half_wide;
uniform float body; // How much there is of it: 1 for a river, less for a veil
varying vec4 drop; // Where in the noise, how far torn and how dense
varying vec3 light_at;
varying float above; // The pool, or the ground where it lands

void vertex(){
	float id=float(INSTANCE_ID);
	vec3 rand=fract((id+1.)*vec3(.61803399,.754877,.569840));
	bool thrown=INSTANCE_ID%5<3;
	// Everything repeats after a whole number of turns of the clock.
	float life=1024./floor(1024./(thrown?mix(1.1,2.1,rand.y):falls)),turns=clock/life+rand.x,age=fract(turns)*life;
	rand=fract(rand+mod(floor(turns),331.)*vec3(.754877,.569840,.618034));
	vec4 way=vec4(MODEL_MATRIX[2].x,MODEL_MATRIX[2].z,MODEL_MATRIX[0].x,MODEL_MATRIX[0].z); // Out over the edge, then aside
	float side=(2.*rand.y-1.)*half_wide;
	vec3 lip=MODEL_MATRIX[3].xyz,at,flight;
	float dense,size;
	if(thrown){
		// From the foot up and out to all sides.
		float push=mix(.5,1.,rand.z*rand.z)*sqrt(body),turn=6.2832*fract(7.*rand.x);
		vec2 out_=vec2(cos(turn),sin(turn))*mix(.6,3.4,fract(13.*rand.z))*push+way.xy*1.4*body;
		flight=vec3(out_.x,mix(2.5,10.,rand.x)*push,out_.y);
		at=lip+vec3(way.x,0.,way.y)*pace*falls+vec3(way.z,0.,way.w)*side*1.1;
		at.y-=4.905*falls*falls;
		at+=flight*age-vec3(0.,4.905*age*age,0.);
		float gone=age/life;
		size=(.45+2.1*gone)*(.6+.9*rand.y)*mix(.4,1.,body);
		dense=smoothstep(0.,.08,gone)*(1.-gone)*(1.-gone)*mix(.5,.8,body);
	}else{
		flight=vec3(way.x*pace,-9.81*age,way.y*pace);
		at=lip+vec3(way.x,0.,way.y)*(pace*mix(.86,1.16,rand.z)*age)+vec3(way.z,0.,way.w)*side*(1.+.1*age);
		at.y-=4.905*age*age;
		size=(.16+.34*age)*(.6+.8*rand.x)*mix(.5,1.,body);
		dense=mix(.3,.55,body)*smoothstep(.25,.9,age)*smoothstep(falls,falls-.1,age);
	}
	at.xz+=wind_here(lip.xz)*.10*age*age;
	light_at=open_shade(at);
	vec3 eye=INV_VIEW_MATRIX[3].xyz,look=at-eye;
	// Whoever stands in it looks through it.
	dense*=smoothstep(.8,5.,length(look));
	look=normalize(look);
	// It lies along its flight, drawn out as far as it goes in a twelfth of a second.
	vec3 along=flight-look*dot(flight,look);
	float long_=length(along);
	along=long_>.01?along/long_:vec3(0.,1.,0.);
	vec3 across=cross(look,along);
	vec3 place=at+along*VERTEX.y*size*(1.+min(2.4,(thrown?.03:.085)*long_/size))+across*VERTEX.x*size;
	if(dense<.004)place=at;
	above=place.y-lip.y+4.905*falls*falls;
	MODELVIEW_MATRIX=VIEW_MATRIX;
	VERTEX=place;
	light_at*=.82+.35*pow(max(0.,dot(look,key_ray)),3.);
	NORMAL=normalize(vec3(0.,.6,0.)+key_ray);
	drop=vec4(rand.xy+.11*age,smoothstep(0.,1.2,age),dense);
}
void fragment(){
	vec2 q=2.*UV-1.;
	vec2 xy=drop.xy+vec2(.13,.10)*q;
	float turn=texture(cloud_cells,xy).r-.47;
	float air=texture(cloud_cells,xy*5.3+.4*turn).r-.47,fine=texture(cloud_cells,xy*17.+.3*air).r-.47;
	float body_=.72-length(q)+1.25*turn+1.0*air+.9*fine;
	ALPHA=drop.w*smoothstep(.0,.5,body_)*(1.-smoothstep(.55,1.,length(q)))*smoothstep(-.1,.5,above);
	ALBEDO=vec3(.90,.94,.96)*light_at*clamp(.92+.8*air+.7*fine-.12*q.y,.5,1.15);
	ROUGHNESS=1.;
}
