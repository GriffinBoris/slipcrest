shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/team_ink.gdshaderinc"
#include "res://shaders/silhouette.gdshaderinc"
#include "res://shaders/grime.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough;
uniform float metal;
uniform float fouling;
uniform bool lens;
uniform bool knitted;
uniform bool panel_patch;
uniform sampler2D patch_mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D vista: filter_linear_mipmap, repeat_enable;
uniform sampler2D range_profile: filter_linear_mipmap, repeat_enable;
// Reflection from the same horizon profile and calibrated sky as the
// environment. The mirrored film bends the horizon over the nose bridge.
uniform sampler2D erg : repeat_enable, filter_linear;
float dune(vec2 p){
	return textureLod(erg,(p+2.)/16384.,0.).r*511.9921875-128.;
}
// Trace the local dune field only on the small number of goggle fragments.
// Carry a signed clearance bracket to avoid marching through the crest.
vec3 lens_light(vec3 ray, vec3 eye){
	float phi=atan(ray.x,ray.z);
	float a=asin(clamp(ray.y,-1.,1.));
	float elev=max(.06,asin(clamp(key_ray.y,0.,1.)));
	float alt=max(.0,a);
	float v=alt<elev?.1595*alt/elev:.1595+(alt-elev)*(1.4113/(1.5708-elev));
	vec3 sky=min(textureLod(vista,vec2(.6001+(phi-.785398)/TAU,.5-v/PI),2.).rgb,vec3(5.));
	vec3 rocks=vec3(.105,.088,.072);
	float hill=textureLod(range_profile,vec2(.134+phi/TAU,clamp(1.-(a*1.185+.031)/.287,.001,.999)),1.).a;
	float day=smoothstep(.015,.21,key_ray.y);
	vec3 env=mix(mix(sky,sky*vec3(.50,.63,.97),day)*1.45,rocks,hill*(1.-smoothstep(.14,.24,a)));
	if(ray.y>.54)return env;
	float last=.04;
	float travel=.66;
	for(int i=0;i<31;i++){
		vec3 at=eye+ray*travel;
		if(at.y<dune(at.xz)){
			for(int j=0;j<5;j++){
				float mid=(travel+last)*.5;
				at=eye+ray*mid;
				if(at.y<dune(at.xz))travel=mid;
				else last=mid;
			}
			vec2 p=(eye+ray*travel).xz;
			vec2 r=vec2(2.,0.);
			vec3 n=normalize(vec3(dune(p-r.xy)-dune(p+r.xy),4.,dune(p-r.yx)-dune(p+r.yx)));
			vec3 bed=vec3(.42,.29,.176)*(.31+1.22*max(.0,dot(n,key_ray)));
			return mix(bed,env,smoothstep(120.,550.,travel));
		}
		last=travel;
		travel=travel*1.22+.41;
	}
	return mix(vec3(.19,.123,.075),env,smoothstep(-.04,.03,a));
}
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
	Grime g=gather(panel,outward,COLOR.r);
	float dust=min(.83,fouling*(.226+g.dust)*soil);
	vec3 coat=printed ? print_color(UV,tint.rgb) : tint.rgb;
	if(!printed && shell)coat*=.78;
	if(panel_patch && panel.z<-.195){
		// Race bib on the tail of the bladder, registered to the jacket.
		vec2 uv_plate=vec2(.5-panel.x/.16,.5-(panel.y-.337)/.151);
		vec2 edge=abs(uv_plate-.5);
		float mask=smoothstep(.49,.50,max(edge.x,edge.y));
		vec3 print_sample=texture(patch_mask,(vec2(0.,1152.)+512.*uv_plate)/2048.).rgb;
		float number=clamp(1.-dot(print_sample,vec3(1.)),0.,1.);
		float number_mask=(1.-smoothstep(.25,.277,edge.x))*(1.-smoothstep(.223,.257,edge.y));
		float stripe=1.-smoothstep(.009,.017,abs(uv_plate.y-.836));
		coat=mix(coat,vec3(.011,.017,.027)+.52*vec3(1.,.93,.78)*number*number_mask+stripe*vec3(.55,.065,.009),1.-mask);
	}
	float envelope=clamp((broad-.095)*8.,0.,1.);
	if(knitted){
		vec2 st=vec2(panel.x+panel.z*.71,panel.y)*vec2(2855.,3441.);
		float vis=1.-smoothstep(1.6,4.6,max(fwidth(st.x),fwidth(st.y)));
		float twill=sin(st.x+st.y)*sin(st.x-st.y)*vis;
		coat*=.83+.27*twill+.1*grit;
		dust*=.60;
	}
	// Pinpricks cling near the vent frame and to the edge of the film.
	float salt=smoothstep(.153,.176,grain+.013*grit)*smoothstep(.124,.15,broad);
	dust=clamp(dust*(.78+.63*envelope)+salt*.16*fouling,0.,.85);
	coat*=.91+.089*grit;
	if(lens){
		// Thin-film tint over the curved visor. The sky and sun still
		// come from the actual environment probe and direct specular light.
		float incidence=1.-max(0.,dot(normalize(NORMAL),normalize(VIEW)));
		vec3 reflected=normalize(mat3(INV_VIEW_MATRIX)*reflect(-VIEW,normalize(NORMAL)));
		vec3 return_light=lens_light(reflected,(INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
		float rim=smoothstep(.055,.68,incidence);
		coat=mix(vec3(.93,.465,.075),vec3(.813,.122,.041),rim);
		coat=mix(coat,vec3(.155,.122,.36),smoothstep(.42,.86,incidence));
		coat*=mix(.36,1.,1.-smoothstep(.016,.058,panel.y));
		RADIANCE=vec4(return_light,.978);
		dust*=.08;
		scuffs*=.06;
		g.mud*=.25;
		g.film*=.2;
	}
	vec3 oxide=vec3(.34,.198,.096)*(1.+.24*grit+.16*scuffs);
	coat=mix(coat,vec3(.22,.184,.134),(.073+.13*fouling)*scuffs);
	coat=mix(coat,oxide,dust);
	float roughness=max(mix(clamp(rough+.15*scuffs+.038*grit,.055,.97),.91,dust),knitted?.78:.246);
	float metallic=metal*(1.-dust);
	float shine=knitted?.17:.41;
	soak(g,knitted?1.:.25,coat,roughness,metallic,shine);
	ALBEDO=coat*COLOR.rgb;
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	METALLIC=metallic;
	CLEARCOAT=(shell?1.:0.)*(1.-dust)*(1.-max(g.mud,g.film));
	CLEARCOAT_ROUGHNESS=.045+scuffs*.11+dust*.45;
	AO=clamp(.12+.88*COLOR.r,0.,1.);
	AO_LIGHT_AFFECT=.45;
	if(lens){
		ROUGHNESS=.074+.016*grit+.04*salt;
		METALLIC=.991;
		CLEARCOAT=.22;
	} else {
		ROUGHNESS=roughness;
		ALBEDO*=mix(.61,1.,COLOR.r);
		SPECULAR=shine;
		vec3 smooth_face=normalize(NORMAL);
		float edge=outline(smooth_face);
		CLEARCOAT*=film_outline(smooth_face,VIEW,edge);
		NORMAL=inside_outline(raised(smooth_face,VERTEX,g.height),VIEW,edge);
	}
}
