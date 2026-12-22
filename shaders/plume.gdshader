shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define VIEW_DUST
#include "res://shaders/dust_volume.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;

// Curl and erode the same small pocket of fine material as it expands.
// Reuse the seamless weather turbulence field, at centimetre scale.
float turbulence(vec2 p){
	return texture(cloud_cells,p).r-.5;
}

void fragment(){
	vec2 p=UV*2.-1.;
	float jet=1.-step(0.,seed.x);
	float packet=1.-step(0.,seed.y);
	float rad=.5*diameter.y;
	float f=seed.z;
	float a=seed.x*TAU+f*(seed.y-.5)*2.9;
	mat2 spin=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
	vec2 q=spin*p*.188+seed.xy+vec2(-.061,.091)*f;
	float roll=turbulence(q);
	vec2 curl=vec2(roll,turbulence(q+.42));
	vec2 fold=q+.094*curl;
	float detail=turbulence(fold*2.66-f*.075);
	float fine=turbulence(fold*10.78+.14*detail);
	float noise=roll+.62*detail+.36*fine;
	// Approximate the eye chord through each warped lobe. Shorten that
	// chord by the opaque scene depth so wheels can enter the cloud.
	float body=1.-dot(p,p);
	float thickness=max(0.,body+(1.67-.51*jet)*noise);
	float chord=sqrt(thickness);
	float depth=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	float path=clamp((VERTEX.z-view.z/view.w)/max(.01,rad)+chord,0.,2.*chord);
	float density=smoothstep(0.,.88,thickness)*smoothstep(0.,.31,body);
	float tau=path*density*seed.w*mix(1.02,.49,jet);
	// Keep thin gaps between grains on the edge of the moving sheet.
	tau*=mix(1.,.44+smoothstep(-.24,.25,fine+.51*detail),jet);
	if(packet>.5){
		tau*=mix(.53,1.34,smoothstep(.265,.66,.5+noise));
		tau*=.33+1.27*smoothstep(-.24,.18,turbulence(fold*22.+curl*.33));
	}
	// Keep the sightline clear when a chase camera enters its own
	// plume. Thin the nearby core gradually across an angular cone,
	// without cutting a hole at the rider silhouette. Each viewport
	// evaluates its own ray, independent of the other camera or HUD.
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	float center=1.-smoothstep(.093,.251,length(angle*vec2(1.,.79)));
	float near_view=1.-smoothstep(5.64,8.1,-VERTEX.z);
	tau*=1.-.918*center*near_view;
	float alpha=1.-exp(-tau);
	// A light ray from the visible shell passes through more dust on
	// the far side. In the core the sunlight is filtered to warm brown.
	vec3 sun=mat3(VIEW_MATRIX)*key_ray;
	if(packet>.5){
		vec2 travel=(mat3(VIEW_MATRIX)*MODEL_MATRIX[2].xyz).xy;
		vec2 axis=length(travel)<.001?vec2(1.,0.):normalize(travel);
		sun.xy=vec2(dot(axis,sun.xy),dot(vec2(-axis.y,axis.x),sun.xy));
	}
	vec3 shell=vec3(p,chord*.74);
	float towards=dot(shell,sun);
	float cover=sqrt(max(0.,towards*towards+1.-dot(shell,shell)))-towards;
	float transmission=exp(-max(0.,cover)*(.86+1.36*jet)*density);
	vec3 fill=mix(vec3(.53,.34,.215),vec3(.392,.224,.107),jet);
	vec3 tint=mix(vec3(.76,.54,.344),vec3(.61,.371,.177),jet);
	if(packet>.5){
		fill=vec3(.197,.112,.062);
		tint=vec3(.441,.263,.144);
		transmission*=1.-.63*(-1.-seed.y);
	}
	ALBEDO=mix(fill,tint,transmission)*clamp(.86+.84*noise,.42,1.29);
	ALBEDO*=weather;
	ALPHA=alpha*smoothstep(.85,2.97,-VERTEX.z);
}
void light(){
	// Forward scattering gives backlit fines a soft golden edge. Keep
	// skylight in the umbra, including other lobes of this plume.
	float through=pow(max(0.,dot(-VIEW,LIGHT)),5.);
	float scatter=.29+1.06*through;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(scatter/PI)*mix(ATTENUATION,sqrt(ATTENUATION),.45);
}
