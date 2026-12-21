shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D details : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D dust : source_color, filter_linear_mipmap_anisotropic;
uniform mat4 rest;
uniform bool quad;
uniform bool fork;
uniform bool hardware;
uniform vec4 alloy: source_color;
uniform vec4 race_colour: source_color = vec4(0.);
uniform float buildup : hint_range(0.,1.) = 0.;
uniform vec3 axle_offset;
varying vec3 local;
void vertex(){
	local=(rest*vec4(VERTEX,1.)).xyz;
	if(!quad){
		// Imported lower fork and swingarm are baked into larger mesh parts.
		// Slide the stanchion below the yoke and taper the rear axle's travel
		// to zero at its pivot. Offsets are in each mesh's own local space.
		float stanchion=1.-smoothstep(.45,.76,local.y);
		float swingarm=clamp((-.184-local.z)/.558,0.,1.)*(1.-smoothstep(.45,.538,local.y));
		VERTEX+=axle_offset*(fork?stanchion:swingarm);
	}
}
void fragment(){
	vec3 base=texture(paint,UV).rgb;
	float rough=texture(finish,UV).g;
	vec2 uv=vec2(local.z+.64*local.x,local.y+.31*local.x);
	float soil=texture(dust,uv*1.67).r;
	float mottled=texture(dust,uv*5.172).r;
	float broad=texture(dust,uv*.31).r;
	float patina=smoothstep(.106,.207,.45*soil+.24*mottled+.31*broad);
	float fleck=clamp(14.*(mottled-.15),-.75,.75);
	float luma=dot(base,vec3(.26,.68,.06));
	float grey=1.-smoothstep(.017,.059,max(abs(base.r-base.g),abs(base.g-base.b)));
	float mask=smoothstep(.021,.08,base.b-max(base.r,base.g));
	if(quad)mask=smoothstep(.006,.034,min(base.g,base.r)-base.b);
	vec3 coat=quad ? vec3(.052,.135,.129) : vec3(.813,.051,.008);
	coat=mix(coat,race_colour.rgb,race_colour.a);
	vec3 enamel=coat*(.65+1.36*luma);
	float stripe=fract(3.2*local.y+1.66*local.z);
	enamel=mix(enamel,vec3(.027,.032,.034),smoothstep(.77,.79,stripe)*.84);
	enamel=mix(enamel,vec3(.82,.59,.215),smoothstep(.90,.93,stripe)*(1.-smoothstep(.955,.972,stripe)));
	base=mix(base,enamel,mask);
	rough=mix(rough,.26+.43*soil,mask)+.051*fleck;
	float metal=grey*(1.-smoothstep(.055,.092,luma))*smoothstep(.012,.045,luma)*.32;
	float clay=patina*.224;
	clay*=(1.-smoothstep(.16,.91,local.y));
	clay+=buildup*(.18+.29*(1.-smoothstep(.12,1.29,local.y)))*(.22+.78*patina);
	float scuff=smoothstep(.159,.217,mottled)*smoothstep(.137,.191,soil);
	vec3 sand=vec3(.335,.203,.101)*(1.+.18*fleck);
	ALBEDO=mix(base*(.91+.44*soil+.069*fleck),sand,min(.79,clay+.16*scuff));
	ROUGHNESS=clamp(rough+clay*.5+.094*(mottled-.19),.13,.96);
	METALLIC=metal*(1.-clay);
	NORMAL_MAP=texture(details,UV).rgb;
	NORMAL_MAP_DEPTH=clamp(1.08-.51*clay,.62,1.08);
	SPECULAR=.36;
	CLEARCOAT=mask*.58*(1.-min(.95,clay));
	CLEARCOAT_ROUGHNESS=.215+.37*clay;
	if(hardware){
		CLEARCOAT=0.;
		ALBEDO=mix(alloy.rgb,sand,.4*clay);
		ROUGHNESS=.29+.2*soil+.11*fleck+.39*clay;
		METALLIC=.76;
		NORMAL_MAP=vec3(.5,.5,1.);
	}
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}
