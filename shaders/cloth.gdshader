shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic;
uniform bool trousers=false;
uniform float buildup=0.;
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
	float filter_width=max(length(dFdx(uv)),length(dFdy(uv)));
	float mesh=(1.-smoothstep(.0007,.0038,filter_width))*
	          sin((uv.x+uv.y)*1447.)*sin((uv.y-uv.x)*1762.);
	dye*=.77+grain*.55+.19*wrinkle+.125*mesh;
	dye=mix(dye,vec3(.103,.062,.023),.066*variance+(trousers?.073:0.)*grain);
	float dust=smoothstep(.039,.48,variance+.25*grain)*buildup;
	float sides=.31+.33*abs(axis.x)+.24*max(0.,-axis.z);
	dye=mix(dye,vec3(.347,.191,.089),dust*sides*(trousers?.64:.34));
	ALBEDO=dye*(1.-.16*seams);
	AO=.55+.45*COLOR.r;
	ROUGHNESS=.784+.094*variance-.032*mesh;
	RIM=.125;
	RIM_TINT=.71;
	SPECULAR=.22;
}
