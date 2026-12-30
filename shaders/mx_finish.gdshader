shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/lacquer.gdshaderinc"
#include "res://shaders/silhouette.gdshaderinc"
#include "res://shaders/grime.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 finish : source_color;
uniform sampler2D grit : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D ink : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float metal;
uniform float gloss;
uniform int trim;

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
	float film = .4;
	vec3 p = part;
	float cavity = clamp(COLOR.r,.12,1.);
	// Mask worn edges with the normal arc per unit of surface length.
	// A remote fairing cannot sparkle from an unresolved micro scratch.
	float archive = length(fwidth(part));
	float arc = clamp(length(fwidth(axis)) / max(.003,archive) * .006,0.,1.);
	float close_view = 1.-smoothstep(.003,.024,archive);
	vec2 rub_uv = vec2(p.z+p.x*.583,p.y+p.x*.136);
	float pores=clamp((texture(grit,rub_uv*13.69).g-.11)*27.,-1.,1.);
	float sandblast=texture(grit,rub_uv*1.54+pores*.002).g;
	float haze=smoothstep(.084,.192,sandblast);
	float hairline=texture(grit,rub_uv*vec2(.311,7.63)+vec2(.1,.23)*p.z).g;
	float gouge=close_view*smoothstep(.168,.224,hairline)*smoothstep(.4,1.,haze);
	float etch=close_view*smoothstep(.183,.24,sandblast)*(.68+.32*pores);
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
		vec3 ivory = vec3(.716,.699,.635);
		vec3 gold = vec3(.72,.345,.032);
		vec3 color = (trim == 8 || trim == 14) ? vec3(.925,.043,.006) : base;
		vec3 pigment = graphite*max(0.,1.-dot(layer,vec3(1.)))+
			layer.r*color*vec3(.764,.506,.28)+layer.g*ivory+layer.b*gold;
		// A clear film over printed vinyl with a slightly raised outline.
		float border=clamp(length(fwidth(layer))*.39,0.,1.);
		relief+=.000056*layer.r+.000079*layer.g+.000073*layer.b;
		pigment*=1.-.08*border;
		pigment=mix(pigment,graphite,clamp((etch*.3+gouge*.88)*(.27+arc),0.,.80));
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
		// Moulded plastic under a thick, gloss vinyl wrap.
		coat = cut*(.92-.24*haze);
		film = .5*haze+.6*contact;
		rough+=.103+.064*haze;
		relief+=pores*.000028-.00014*gouge;
		relief += sweep*.00021*contact;
	}else if(trim == 9 || trim == 10){
		// Bias-cut carbon guard and grippy grain on the stitched vinyl seat.
		vec2 twill = (p.zy+vec2(.82,.69)*p.x)*vec2(1276.,1037.);
		float visibility = 1.-smoothstep(.52,3.,max(fwidth(twill.x),fwidth(twill.y)));
		float weave = visibility*sin(twill.x+twill.y)*sin(twill.x-twill.y);
		base *= 1.+.36*weave;
		coat = trim == 9 ? 1. : 0.;
		film = .1;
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
	if(trim==0)base*=vec3(.76,.49,.35);
	// The factory-applied heat tint on the silencer gives way to
	// circumferential brushed bands, scratches and bright rivet heads.
	if(trim==8 || trim==11 || trim==12 || trim==13){
		float polished=smoothstep(.12,.93,haze)*arc;
		vec3 alloy=mix(vec3(.222,.234,.249),vec3(.56,.533,.50),.38+.34*pores+.24*haze);
		base=mix(base,alloy,(trim==8?.026:.39)*close_view);
		base=mix(base,vec3(.589,.607,.626),.41*polished);
		rough=mix(rough,.202+.107*pores,polished);
		rough+=.092*haze;
		relief+=pores*.000064+etch*.00012;
	}
	Grime g = gather(part,axis,cavity);
	float lower = 1.-smoothstep(.26,1.17,height);
	float settled = .055+.56*lower+.18*max(0.,axis.y)+.34*(1.-cavity);
	float freckle = smoothstep(.153,.222,mineral+.028*fleck+.023*scuff);
	float clay = clamp((.042+.093*lower)*sand+.113*freckle*lower
		+g.dust*settled*(.074+.797*sand+.514*freckle),0.,.86);
	float tarnish = (1.-cavity)*.72+pow(lower,2.)*.38;
	float spots=clamp(.72*haze+.56*etch+.18*pores,0.,1.);
	clay=clamp(clay+spots*tarnish*.24+(.036+.15*lower)*gouge,0.,.81)*(1.-.75*g.wet);
	vec3 earth = vec3(.302,.168,.081)*(1.+.34*fleck+.24*pores);
	base=team_ink(base,part);
	if(coat>.5)base=pigment_flop(base,normalize(NORMAL),VIEW,.3);
	vec3 surface = mix(base,earth,clay);
	rough = clamp(rough*(1.-.30*metallic)+.47*clay+.052*fleck,.08,.928);
	metallic *= 1.-clay;
	float shine = .36;
	soak(g,max(clay,trim==10 ? .6 : 0.),surface,rough,metallic,shine);
	ALBEDO = surface*(.12+.88*cavity*cavity)*open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	AO = cavity;
	AO_LIGHT_AFFECT = .47;
	ROUGHNESS = rough;
	METALLIC = metallic;
	SPECULAR = shine;
	CLEARCOAT = max(coat*(1.-clay),g.wet)*(1.-max(g.mud,g.film));
	CLEARCOAT_ROUGHNESS = film_roughness(clay,film);
	// Derivatives in camera space keep the fine relief attached to the
	// casting without a second normal atlas or tangents on every fastener.
	relief += fleck*.000086*clay;
	vec3 du = dFdx(VERTEX), dv = dFdy(VERTEX);
	vec3 u = cross(dv,NORMAL), v = cross(NORMAL,du);
	float det = dot(du,u);
	vec3 slope = sign(det)*(dFdx(relief)*u+dFdy(relief)*v)/max(abs(det),1e-8);
	vec3 smooth_face = normalize(NORMAL);
	float edge = outline(smooth_face);
	NORMAL = inside_outline(raised(normalize(NORMAL-clamp(slope,vec3(-.23),vec3(.23))),VERTEX,g.height),VIEW,edge);
	CLEARCOAT *= film_outline(smooth_face,VIEW,edge);
}
