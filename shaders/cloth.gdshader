shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic;
uniform bool trousers=false;
varying vec3 pos;
varying vec3 axis;
void vertex(){
	pos=VERTEX;
	axis=NORMAL;
}
void fragment(){
	vec2 uv=vec2(pos.x+pos.z*.67,pos.y+pos.z*.08);
	float variance=texture(wear,uv*2.8).r;
	float seams=smoothstep(.905,.96,abs(axis.x));
	float wrinkle=sin(pos.y*145.+pos.z*44.+pos.x*16.+variance*2.)*.5+.5;
	float grain=texture(wear,uv*11.).g;
	vec3 dye=tint.rgb*pow(max(COLOR.rgb,vec3(.04)),vec3(1.2));
	dye*=.78+grain*.46+.17*wrinkle;
	dye=mix(dye,vec3(.103,.062,.023),.066*variance+(trousers?.073:0.)*grain);
	ALBEDO=dye*(1.-.16*seams);
	ROUGHNESS=.81;
	RIM=.125;
	RIM_TINT=.71;
	SPECULAR=.22;
}
