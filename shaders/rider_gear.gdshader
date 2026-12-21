shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough;
uniform float metal;
uniform float fouling;
uniform float buildup=0.;
uniform bool lens;
uniform bool shell;
varying vec3 panel;
varying vec3 outward;
void vertex(){
	panel=VERTEX;
	outward=NORMAL;
}
void fragment(){
	vec2 uv=vec2(panel.x-.72*panel.z,panel.y+.38*panel.z);
	float flecks=texture(wear,uv*18.).r;
	float grit=texture(wear,uv*4.).b;
	float impact=clamp(.36*abs(outward.x)+.62*max(0.,-outward.z)+.38*max(0.,outward.y),.14,1.);
	float dust=smoothstep(.05,.59,grit+.39*flecks)*fouling*(.10+buildup)*impact;
	vec3 coat=tint.rgb;
	if (lens){
		// Thin-film tint over the curved visor. No fixed sky reflection.
		float incidence=1.-max(0.,dot(normalize(NORMAL),normalize(VIEW)));
		float band=clamp(.79*incidence+(panel.y+.02)*9.,0.,1.);
		coat=mix(coat,vec3(.72,.055,.008),smoothstep(.21,.88,band));
		coat=mix(coat,vec3(.076,.008,.172),smoothstep(.72,1.,band));
	}
	float scuffs=smoothstep(.29,.69,flecks)*smoothstep(.07,.22,grit);
	coat=mix(coat,vec3(.16,.13,.093),.12*scuffs);
	ALBEDO=mix(coat*COLOR.rgb,vec3(.34,.19,.083),dust);
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ROUGHNESS=mix(clamp(rough+.083*scuffs,.09,.97),.91,dust);
	METALLIC=metal*(1.-dust);
	CLEARCOAT=(shell?.38:0.)*(1.-dust);
	CLEARCOAT_ROUGHNESS=.16+scuffs*.06+dust*.31;
	AO=.56+.44*COLOR.r;
}
