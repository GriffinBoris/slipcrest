shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/lacquer.gdshaderinc"
#include "res://shaders/grime.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

// Screen printed rally panels, with UV islands for the physical plaques,
// number boards, wing panels and dash. No depth offset or transparent layer.
uniform sampler2D ink : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grit : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 finish : source_color = vec4(1.);
uniform float gloss = .73;
uniform float metal = .09;
varying vec3 local;
varying vec3 facing;

#include "res://shaders/graphics.gdshaderinc"
void vertex(){
	local = VERTEX;
	facing = NORMAL;
}

void fragment(){
	vec3 dye = texture(ink,UV).rgb * finish.rgb;
	vec2 plane = local.zy + local.x * vec2(.826,-.491);
	float valley = clamp(COLOR.r,.12,1.);
	float chipped = texture(grit,plane*vec2(.64,5.21)).r;
	float grit_mask = texture(grit,plane*2.45).r;
	float variation = texture(grit,plane*.619).r;
	float grain = clamp((texture(grit,plane*13.8).g-.118)*16.,-.93,.93);
	float coarse = smoothstep(.107,.206,.57*grit_mask+.43*variation+.012*grain);
	float wear = 1.-smoothstep(.4,1.3,local.y);
	float blast = smoothstep(.18,.238,chipped)*wear;
	Grime g = gather(local,facing,valley);
	float sand = (.12*wear + (.09+.56*wear+.25*max(0.,facing.y))*g.dust)
		*(.23+.77*coarse) + .17*(1.-valley);
	sand *= 1.-.75*g.wet;
	dye *= 1.+.037*grain;
	dye = mix(dye,vec3(.068,.055,.041),.66*blast*coarse);
	dye=pigment_flop(team_ink(dye,local),unit(NORMAL,VIEW),VIEW,.55);
	float metallic = max(metal,.42*(1.-smoothstep(.12,.45,min(dye.r,min(dye.g,dye.b)))))*(1.-sand);
	float rough = clamp(1.-gloss+.044*grain+.25*blast+.4*sand,.19,.94);
	float shine = .5;
	dye = mix(dye,vec3(.335,.203,.101)*(1.+.144*grain),sand);
	soak(g,sand,dye,rough,metallic,shine);
	ALBEDO = dye*(.47+.53*valley);
	ALBEDO *= open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	AO = valley*skylight;
	METALLIC = metallic;
	ROUGHNESS = rough;
	SPECULAR = shine;
	CLEARCOAT = max(1.-.86*sand,g.wet)*(1.-max(g.mud,g.film));
	CLEARCOAT_ROUGHNESS = film_roughness(sand,blast);
	NORMAL = raised(unit(NORMAL,VIEW),VERTEX,g.height);
}
