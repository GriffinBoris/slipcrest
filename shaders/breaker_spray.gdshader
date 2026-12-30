shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"

uniform float seconds;
uniform sampler2D opaque_depth : hint_depth_texture, filter_nearest, repeat_disable;
varying vec4 drop;
varying vec3 light_at;
varying float radius;
varying float altitude;

void vertex(){
	vec3 bed=MODEL_MATRIX[3].xyz;
	bed.x+=16368.*round((CAMERA_POSITION_WORLD.x-bed.x)/16368.);
	vec2 p=bed.xz;
	vec2 camera=p-CAMERA_POSITION_WORLD.xz;
	float range_fade=1.-smoothstep(243.,388.,length(camera));
	// Reject the distant coast in each camera before evaluating waves.
	if(range_fade<=.0 || dot(bed-CAMERA_POSITION_WORLD,INV_VIEW_MATRIX[2].xyz)>18.){
		VERTEX=vec3(0.);
		MODELVIEW_MATRIX=mat4(1.);
		MODELVIEW_MATRIX[3].z=1.;
	}else{
		vec2 side=INSTANCE_CUSTOM.xy;
		float strength=length(side);
		float transmission=INSTANCE_CUSTOM.z;
		float inland=INSTANCE_CUSTOM.w;
		float id=float(INSTANCE_ID/2);
		float fine=float(INSTANCE_ID%2);
		vec3 rand=fract((id+1.)*vec3(.61803399,.314459,.13763));
		// Each crest is sampled at emission. Stagger the release of the
		// coarser sheet and the mist that lingers above it. A 1.5 second
		// flight divides the wave period exactly, including replay seeks.
		float age=mod(seconds-1.5*rand.x-.13*fine,1.5);
		float launch=seconds-age;
		float level=surf_at(p,bed.y,sets_at(p,inland,transmission),launch,0.).level;
		float lift=strength*smoothstep(.029,.91,level);
		float speed=(1.8+5.5*sqrt(lift))*(.89+.19*rand.y);
		vec2 tangent=vec2(-side.y,side.x);
		float time=age*(1.-.34*fine);
		vec2 spread=side*(.43+.28*rand.z)+tangent*(rand.y-.5);
		vec2 center=p+.58*side+1.55*spread*time;
		float y=.31*level+speed*time-4.905*time*time;
		float fade=smoothstep(.0,.132,age)*(1.-smoothstep(1.03,1.5,age));
		fade*=smoothstep(.02,.24,lift)*range_fade*smoothstep(-.11,.48,y);
		float width=(1.34+1.92*lift+2.83*age)*(.8+.44*rand.z);
		float height=.56+1.33*max(y,0.)+1.51*age;
		y*=.58+.17*fine;
		vec2 diam=vec2(width,height)*(1.+.5*fine);
		radius=height*.5;
		vec3 anchor=vec3(center.x,y,center.y);
		mat4 model=mat4(1.);
		model[3]=VIEW_MATRIX*vec4(anchor,1.);
		MODELVIEW_MATRIX=model;
		VERTEX.xy*=diam;
		VERTEX.x+=VERTEX.y*dot(side,INV_VIEW_MATRIX[0].xz)*.4;
		altitude=(INV_VIEW_MATRIX*vec4(VERTEX,0.)).y+y;
		if(fade<=.001)VERTEX=vec3(0.);
		light_at=open_shade(anchor);
		drop=vec4(rand.yz+fine*.43,age+fine*2.,fade*(.32+.33*lift)*(1.-.47*fine));
	}
}

void fragment(){
	float mist=step(2.,drop.z);
	float age=drop.z-2.*mist;
	float height=1.-UV.y;
	float spread=mix(.47+.49*height+.23*age,1.,mist);
	vec2 q=vec2((2.*UV.x-1.)/spread,2.*height-1.);
	vec2 xy=drop.xy+.183*q-.056*age*vec2(.27,1.);
	float turn=texture(cloud_cells,xy).r-.5;
	float air=texture(cloud_cells,xy*3.95+.18*turn).r-.5;
	float grain=texture(cloud_cells,xy*19.5+.65*turn).r-.5;
	// Erode the sheet along diverging paths, then feather the fine
	// mist upward. The lower edge stays with the foot of the breaker.
	vec2 ray=vec2(q.x+.169*turn,(height-age*.27)*.195);
	float jet=texture(cloud_cells,ray+drop.xy).r-.5;
	float spray=.68*turn+air*.38+grain*.35+(1.-mist)*.89*jet;
	float shell=1.-.58*q.x*q.x-.73*q.y-.19*q.y*q.y;
	float rim=smoothstep(.0,.43,1.-abs(q.x))*smoothstep(.0,.22,1.-abs(q.y));
	float body=smoothstep(.08,1.11,shell+spray*1.93)*rim;
	float depth=textureLod(opaque_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	float edge=smoothstep(.0,radius,VERTEX.z-behind.z/max(behind.w,.0001));
	float density=drop.w*body*edge*smoothstep(.04,.57,altitude);
	ALPHA=density*smoothstep(.08,.78,.54+grain+.59*air)*smoothstep(.89,3.1,-VERTEX.z);
	ALBEDO=light_at*vec3(.51,.629,.68);
}

void light(){
	float glint=pow(max(.0,dot(-VIEW,LIGHT)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(.61+.55*glint)/PI*mix(.13,1.,ATTENUATION);
}
