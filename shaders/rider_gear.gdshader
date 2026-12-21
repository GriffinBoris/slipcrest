shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/team_ink.gdshaderinc"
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
	// Separate grit caught along seals, dusty pale swaths, and the thin
	// layer of scuffed polish. Frequencies follow physical panel dimensions.
	// Weight by the panel normal, so no projection stretches across the
	// rounded toe or the helmet's crown.
	vec3 w=pow(abs(outward),vec3(4.));
	w/=max(.001,dot(w,vec3(1.)));
	vec3 p=panel*2.65;
	float grain=dot(w,vec3(texture(wear,p.zy).r, texture(wear,p.xz).r, texture(wear,p.xy).r));
	float broad=texture(wear,vec2(panel.x+.61*panel.z,panel.z+.72*panel.y)*.717).r;
	float score=texture(wear,uv*vec2(.76,7.8)).r;
	float grit=clamp((grain-.146)*36.,-1.,1.);
	float patina=smoothstep(.133,.168,.58*broad+.42*grain);
	float scuffs=smoothstep(.149,.196,score)*(.72+.28*grit);
	float cavity=1.-COLOR.r;
	float impact=.35+.24*abs(outward.x)+.45*max(0.,-outward.z)+.32*max(0.,outward.y);
	float soil=clamp(impact*(.19+.85*patina)+.48*cavity,0.,1.24);
	float dust=min(.83,fouling*(.226+buildup)*soil);
	vec3 coat=printed ? print_color(UV,tint.rgb) : tint.rgb;
	coat*=.91+.089*grit;
	if(lens){
		// Thin-film tint over the curved visor. The sky and sun still
		// come from the actual environment probe and direct specular light.
		float incidence=1.-max(0.,dot(normalize(NORMAL),normalize(VIEW)));
		float band=clamp(.51*incidence+(panel.y+.025)*15.,0.,1.);
		coat=mix(tint.rgb,vec3(.48,.049,.006),smoothstep(.15,.72,band));
		coat=mix(coat,vec3(.023,.008,.092),smoothstep(.51,.92,band));
		coat*=.86-.56*smoothstep(.32,.82,incidence);
		dust*=.18;
		scuffs*=.08;
	}
	vec3 oxide=vec3(.34,.198,.096)*(1.+.24*grit+.16*scuffs);
	coat=mix(coat,vec3(.22,.184,.134),(.073+.13*fouling)*scuffs);
	ALBEDO=mix(coat,oxide,dust)*COLOR.rgb;
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ROUGHNESS=mix(clamp(rough+.15*scuffs+.038*grit,.055,.97),.91,dust);
	METALLIC=metal*(1.-dust);
	CLEARCOAT=(shell?.43:0.)*(1.-dust);
	CLEARCOAT_ROUGHNESS=.147+scuffs*.19+dust*.41;
	AO=.38+.62*COLOR.r;
}
