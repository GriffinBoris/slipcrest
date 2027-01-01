shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,skip_vertex_transform,shadows_disabled;
// Steam over hot water. A cloud climbs from its spot, swells, rolls over, thins out and goes
// with the wind, which takes hold of it more the higher it gets. Those of the great vent come
// off its column with the push of that moment, so they lean away from it and stay for a while
// after the last water is down.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/billow.gdshaderinc"
#include "res://shaders/geyser.gdshaderinc"
uniform float clock;
// The outbreak that feeds this steam: seconds since it, how high and how long. A field of
// quiet spots has a height of 0.
uniform float since;
uniform float high;
uniform float lasts;
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
varying vec2 corner;
varying flat vec4 folds_at; // Where the big and the small folds of this cloud lie
varying flat vec2 body; // How dense it is, and its size in metres
varying flat vec3 light_at;

void vertex(){
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	// How strong a spot is and how wide.
	vec4 spot=INSTANCE_CUSTOM;
	float id=float(INSTANCE_ID);
	bool great=high>0.;
	vec4 r=chances(id*3.71+1.3);
	float life=great?mix(10.,19.,r.x):mix(6.,11.,r.x),turns=(great?since:clock)/life+r.y,age=fract(turns),t=age*life;
	r=chances(id*3.71+floor(turns)*1.9+7.7);
	vec4 s=chances(id*5.3+floor(turns)*2.7+3.1);
	vec3 root=MODEL_MATRIX[3].xyz;
	vec2 aside=vec2(cos(TAU*r.z),sin(TAU*r.z))*sqrt(max(0.,r.y));
	float up,metres,power;
	vec2 drift;
	if(great){
		float push=push_at(since-t,lasts),boil=smoothstep(-26.,-3.,since-t)*(1.-smoothstep(lasts,lasts+14.,since-t));
		power=max(push,.24*boil);
		// It leaves the column at any height and still goes on with it for a moment.
		float from=push*push*high*mix(.02,.80,r.w);
		root.xz+=(aside+TRADE_WIND)*(spot.y+.08*from);
		up=from+.30*sqrt(max(0.,19.62*high))*push*s.x*(1.-exp(-t))+mix(.5,1.5,s.y)*t;
		metres=(.7+1.6*push+.40*t)*mix(.7,1.4,s.z);
		drift=wind_here(root.xz)*mix(3.2,5.,s.w)*(t-1.3*(1.-exp(-t/1.3)));
	}
	else{
		power=spot.x;
		root.xz+=aside*spot.y;
		up=1.15*sqrt(power)*(.7+.6*s.y)*t*(1.-.35*age);
		metres=(.5+.50*t)*(.7+.6*s.z)*sqrt(power);
		drift=wind_push(root.xz,SHRUBS)*1.7*(t-1.7*(1.-exp(-t/1.7)));
	}
	vec3 p=root+vec3(drift.x,up,drift.y),seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
	float dense=smoothstep(0.,.16,age)*(1.-age)*sqrt(max(0.,1.-age))*mix(.5,1.,s.w)*(great?1.35*power:.50*min(1.,.55+.45*power));
	// A wall of haze would cost the whole screen of whoever stands in it.
	dense*=smoothstep(.5*metres,2.2*metres+3.,length(seen));
	if(dense>.01&&seen.z<metres){
		vec2 size=metres*vec2(1.25,1.);
		seen.xy+=corner*size;
		VERTEX=seen;
		body=vec2(dense,metres);
		// The folds roll upward, the small ones faster.
		folds_at=vec4(r.xw+vec2(0.,.018*t),s.xz+vec2(0.,.05*t));
		light_at=open_shade(p);
	}
	NORMAL=vec3(0.,0.,1.);
}

void fragment(){
	if(dot(corner,corner)>=1.) discard;
	vec2 q=corner*vec2(1.,-1.);
	vec4 big=texture(billow,folds_at.xy+.27*q,3.),small=texture(billow,folds_at.zw+.62*q,3.);
	big.yz-=.5;
	small.yz-=.5;
	float crease,rim=rolling(corner,big,small,texture(cloud_cells,folds_at.zy+.21*q).r-.5,NORMAL,crease);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	float tau=2.2*body.x*rim*clamp((VERTEX.z-behind.z/behind.w)/(.6*body.y),0.,1.);
	if(tau<.004) discard;
	ALPHA=1.-exp(-tau);
	ALBEDO=vec3(.82,.85,.88)*light_at*mix(vec3(.72,.78,.86),vec3(1.),crease);
	AO=mix(.6,1.,crease);
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(crease*exp(-2.*tau));
}
