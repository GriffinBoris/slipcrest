shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/soil_tint.gdshaderinc"

// Water in the air. One instance is the stretch of its path that a tire covered
// between two samples, and every point of a strip is a bit of water that left the
// tire there and has been falling since. The transform holds both ends, their ages
// and how fast the tire moved. Two values share each other number, one per end.
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec4 grain;
varying vec4 sheet;
varying vec3 tinted;

vec2 ends(float packed) {
	float a = floor(packed/4096.);
	return vec2(a,packed-a*4096.)/4095.;
}
float along(float packed, float k) {
	vec2 v = ends(packed);
	return mix(v.x,v.y,k);
}

void vertex() {
	float k = VERTEX.x, lip = VERTEX.y, hand = VERTEX.z;
	vec3 from = vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x);
	vec3 to = vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	vec3 at = mix(from,to,k);
	float age = max(0.,mix(MODEL_MATRIX[3].x,MODEL_MATRIX[3].y,k));
	vec2 pace = mix(vec2(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z),vec2(MODEL_MATRIX[2].z,MODEL_MATRIX[3].z),k);
	float girth = mod(INSTANCE_CUSTOM.w,8.);
	float speed = length(pace);
	vec2 on = speed>.05 ? pace/speed : vec2(0.,1.);
	vec2 left = vec2(on.y,-on.x);
	float curtain = step(1.5,hand);
	float jet = max(curtain,1.-abs(hand));
	float lean = hand*(along(COLOR.a,k)*2.-1.);
	float density = mix(along(COLOR.b,k)*(1.+.8*lean),along(INSTANCE_CUSTOM.z,k)*mix(1.,.7,curtain),jet);
	float across = (lip*2.-1.)*(1.-curtain);
	// A sheet opens like a fan. Its foot runs flat over the water and its lip goes
	// highest. A jet is a tall narrow arch behind the tire, and what leaves the
	// lugs more slowly fills the space below.
	float rise = along(INSTANCE_CUSTOM.y,k);
	float up = mix(along(COLOR.g,k)*16.*(.10+.90*lip)*(1.+.5*lean),rise*16.*(1.-.32*across*across)*mix(1.,.25+.75*lip,curtain),jet);
	vec2 flat_run = mix(on*(.20*speed)+left*(hand*along(COLOR.r,k)*16.*(1.05-.35*lip)*(1.+.8*lean)),
		on*(.12*speed-along(INSTANCE_CUSTOM.x,k)*32.*mix(1.,.55+.45*lip,curtain))+left*(across*(.5+1.1*rise)),jet);
	float carried = age/(1.+.45*age);
	at.xz += left*girth*.5*mix(hand,across,jet)+flat_run*carried;
	float high = up*age-4.905*age*age;
	at.y += high+.02;
	// It thins out as it spreads and is gone where it falls back.
	float falling = up-9.81*age;
	float landed = smoothstep(-.03,.22,high+max(0.,falling)*.12);
	float thin = 1./(1.+mix(1.6,2.6,jet)*age*age+age);
	sheet = vec4(density*thin*landed*(1.-smoothstep(.75,1.12,age)),lip,age,mix(lip*lip,across*across,jet*(1.-curtain)));
	grain = vec4(mix(from.xz,to.xz,k),INSTANCE_CUSTOM.w,jet);
	tinted = open_shade(at);
	vec2 soil = soil_at(at);
	tinted *= mix(vec3(1.),vec3(.60,.48,.35),.8*soil.x);
	VERTEX = (VIEW_MATRIX*vec4(at,1.)).xyz;
	vec2 whole = ends(mix(COLOR.b,INSTANCE_CUSTOM.z,jet));
	if (whole.x+whole.y<.02) VERTEX = vec3(0.);
}

float turbulence(vec2 p) { return texture(cloud_cells,p).r-.5; }

void fragment() {
	float lip = sheet.y, age = sheet.z, jet = grain.w;
	// The pattern belongs to the water, so it is drawn out as the sheet spreads.
	vec2 path = vec2(.83*grain.x+.56*grain.y,.83*grain.y-.56*grain.x);
	vec2 q = vec2(path.x+.61*path.y,mix(.8,2.6,jet)*lip+.23*path.y)+floor(grain.z/4096.)*vec2(3.7,1.9);
	float fold = turbulence(q*vec2(.55,.41));
	float strand = turbulence(q*vec2(2.3,.62)+.22*fold);
	float bead = turbulence(q*vec2(7.9,4.3)-.31*strand);
	float relief = fold+.62*strand+.42*bead;
	// Whole where it leaves the water. Holes open, then threads, then drops.
	float torn = smoothstep(.04,.62,age);
	float rim = sheet.w;
	// Where little water leaves the tire it leaves in drops, so a sheet has a
	// ragged beginning and end as well.
	float low = mix(mix(-.75,-.42,jet),.02,torn)+mix(.55,.85,jet)*rim+.55*(1.-smoothstep(0.,.22,sheet.x));
	float body = smoothstep(low,low+mix(.55,.30,torn),relief)*(1.-smoothstep(mix(.78,.45,jet),1.,rim));
	float raw = textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	float clear = clamp((VERTEX.z-behind.z/behind.w)/.22,0.,1.);
	float tau = 2.4*sheet.x*body*(.65+1.3*max(0.,strand+.7*bead+.1))*clear;
	// A sheet is a cloud of drops, so it has no line where it is seen from its edge.
	vec3 face = cross(dFdx(VERTEX),dFdy(VERTEX));
	tau *= smoothstep(.03,.40,abs(dot(face,VIEW))/max(1e-9,length(face)));
	// Keep the sight line open when a camera follows through its own spray.
	vec2 angle = VERTEX.xy/max(.05,-VERTEX.z);
	tau *= 1.-.8*(1.-smoothstep(.09,.27,length(angle*vec2(1.,.8))))*(1.-smoothstep(5.,8.,-VERTEX.z));
	ALPHA = (1.-exp(-tau))*smoothstep(.8,2.6,-VERTEX.z);
	ALBEDO = mix(vec3(.47,.57,.60),vec3(.96,.99,1.),smoothstep(-.35,.45,relief))*tinted;
}

void light() {
	float through = pow(max(0.,dot(-VIEW,LIGHT)),5.);
	DIFFUSE_LIGHT += LIGHT_COLOR*((.31+1.05*through)/PI)*mix(ATTENUATION,sqrt(ATTENUATION),.45);
}
