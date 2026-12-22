shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 finish : source_color;
uniform sampler2D grit : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D ink : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float metal;
uniform float gloss;
uniform int trim;
uniform float buildup : hint_range(0.,1.) = 0.;

varying vec3 part;
varying vec3 axis;
varying vec2 uv;
varying float height;

#include "res://shaders/graphics.gdshaderinc"
void vertex(){
	part = VERTEX;
	axis = NORMAL;
	height = part.y;
	// The decal cutouts are defined in each panel's own rest space, so
	// mirrored number boards read correctly on both sides at full lock.
	vec2 sheet = vec2(0.);
	vec2 size = vec2(1024., 512.);
	if(trim == 1 || trim == 2){
		sheet.x = part.x > 0. ? 1024. : 0.;
		if(trim == 1){
			uv = vec2((part.z + .956)/.84, (1.05 - part.y)/.42);
		}else{
			uv = vec2((part.z + .19)/.6, (1. - part.y)/.4);
			sheet.y = 512.;
			size.y = 640.;
		}
	}else if(trim == 3){
		uv = vec2(.5 + part.x/.3, (1.24 - part.y)/.32);
		sheet.y = 1152.;
		size = vec2(512.);
	}else if(trim == 4 || trim == 5){
		bool tail = trim == 5;
		uv = tail ? vec2(.5 - part.x/.27, (-.444 - part.z)/.67)
				  : vec2(.5 + part.x/.25, (part.z - .21)/.96);
		sheet = vec2(tail ? 1536. : 1024., 1152.);
		size = vec2(512., 896.);
	}else if(trim == 6){
		uv = vec2(.5 - sign(part.x)*(part.z + .018)/.094,(.28 - part.y)/.29);
		sheet = vec2(512.,1152.);
		size = vec2(512.);
		height += .347;
	}else if(trim == 7){
		uv = vec2(.5 + sign(part.x)*(abs(part.x) - .341)/.295,(1.27 - part.y)/.13);
		sheet = vec2(0.,1664.);
		size = vec2(512.,256.);
	}else if(trim == 8){
		uv = vec2(.5+(part.z+.629)/.137, .5-(part.y-.721-(.466+part.z)*(-.273))/.061);
		sheet = vec2(512.,1664.);
		size = vec2(512.,256.);
	}else if(trim == 14){
		uv = vec2((-part.y-.17)/.222, .5+part.z/.046);
		sheet = vec2(part.x > 0. ? 0. : 512.,1920.);
		size = vec2(512.,128.);
		height = .455+part.y*.22;
	}else{
		uv = vec2(0.);
	}
	uv = (sheet + size*uv)/2048.;
}

void fragment(){
	vec3 base = finish.rgb;
	float rough = 1.-gloss;
	float metallic = metal;
	float coat = 0.;
	vec3 p = part;
	float cavity = clamp(COLOR.r,.12,1.);
	vec2 grain = p.zy + vec2(.774,-.447)*p.x;
	float mineral = texture(grit,grain*2.88).r;
	float fleck = clamp((texture(grit,grain*13.).g-.117)*20.,-.84,.84);
	float broad = texture(grit,grain*.69).r;
	float sand = smoothstep(.114,.206,.35*mineral+.65*broad+.014*fleck);
	// In contact areas the graphics dull first, then repeated boot passes
	// expose the dark plastic below. Abrasion runs along the bike's length.
	float sweep = texture(grit,vec2(p.z*.49+p.x,p.y*5.33-p.z*1.286)).r;
	float scuff = smoothstep(.159,.216,sweep);
	float relief = (fleck-.36)*.000024;
	if((trim > 0 && trim <= 8) || trim == 14){
		vec3 layer = texture(ink,uv).rgb;
		vec3 graphite = vec3(.007,.009,.014);
		vec3 ivory = vec3(.925,.914,.874);
		vec3 gold = vec3(.986,.469,.013);
		vec3 color = (trim == 8 || trim == 14) ? vec3(.925,.043,.006) : base;
		vec3 pigment = graphite*max(0.,1.-dot(layer,vec3(1.)))+
			layer.r*color+layer.g*ivory+layer.b*gold;
		float cut = 1.;
		if(trim == 8){
			vec2 st = abs(uv-vec2(.375,.875))*vec2(8.,16.);
			cut = (1.-smoothstep(.963,1.,max(st.x,st.y))) * smoothstep(.01,.21,-axis.x);
		}
		if(trim == 14){
			vec2 st = abs(uv-vec2(part.x>0. ? .125 : .375,.96875))*vec2(8.,32.);
			cut = 1.-smoothstep(.929,1.,max(st.x,st.y));
		}
		float contact = trim == 1 || trim == 2 ?
			(1.-smoothstep(.1,.34,abs(p.z+.103)))*(1.-smoothstep(.682,.973,p.y)) : 0.;
		float nick = smoothstep(.173,.224,mineral+.013*fleck)*scuff;
		base = mix(base,pigment,cut);
		base = mix(base,graphite,clamp(nick*(.17+1.46*contact),0.,.98));
		metallic *= 1.-cut;
		rough += .043+.071*scuff+.088*contact+.033*fleck;
		coat = cut*.364;
		relief += sweep*.00021*contact;
	}else if(trim == 9 || trim == 10){
		// Bias-cut carbon guard and grippy grain on the stitched vinyl seat.
		vec2 twill = (p.zy+vec2(.82,.69)*p.x)*vec2(1276.,1037.);
		float visibility = 1.-smoothstep(.52,3.,max(fwidth(twill.x),fwidth(twill.y)));
		float weave = visibility*sin(twill.x+twill.y)*sin(twill.x-twill.y);
		base *= 1.+.36*weave;
		coat = trim == 9 ? .52 : 0.;
		rough += .083*weave+.054*fleck;
		relief += weave*.000074;
	}else{
		// Cast aluminum and fine longitudinal marks from brushing the can.
		float mill = clamp((texture(grit,vec2(p.z*1.39+p.x,p.y*17.+p.z*3.)).r-.15)*16.,-.78,.78);
		base *= 1.+.091*mill;
		rough += .115*mill;
		relief += mill*.000059;
		if(trim == 11 && p.x<-.095 && p.y>.48 && p.y<.682){
			float heat = (1.-smoothstep(.008,.068,abs(p.y-.52))) * (.5+.5*sin(67.*p.z));
			base *= mix(vec3(1.),vec3(.564,.613,.854),heat*.64);
		}
	}
	float lower = 1.-smoothstep(.26,1.17,height);
	float settled = .055+.56*lower+.18*max(0.,axis.y)+.34*(1.-cavity);
	float freckle = smoothstep(.153,.222,mineral+.028*fleck+.023*scuff);
	float clay = clamp((.042+.093*lower)*sand+.113*freckle*lower
		+buildup*settled*(.074+.797*sand+.514*freckle),0.,.86);
	vec3 earth = vec3(.377,.219,.117)*(1.+.235*fleck);
	base=team_ink(base,part);
	ALBEDO = mix(base,earth,clay)*(.238+.762*cavity)*open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	AO = cavity;
	AO_LIGHT_AFFECT = .47;
	ROUGHNESS = clamp(rough+.47*clay+.052*fleck,.166,.928);
	METALLIC = metallic*(1.-clay);
	SPECULAR = .428;
	CLEARCOAT = coat*(1.-clay);
	CLEARCOAT_ROUGHNESS = .269+.096*scuff+.366*clay;
	// Derivatives in camera space keep the fine relief attached to the
	// casting without a second normal atlas or tangents on every fastener.
	relief += fleck*.000086*clay;
	vec3 du = dFdx(VERTEX), dv = dFdy(VERTEX);
	vec3 u = cross(dv,NORMAL), v = cross(NORMAL,du);
	float det = dot(du,u);
	vec3 slope = sign(det)*(dFdx(relief)*u+dFdy(relief)*v)/max(abs(det),1e-8);
	NORMAL = normalize(NORMAL-clamp(slope,vec3(-.23),vec3(.23)));
}
