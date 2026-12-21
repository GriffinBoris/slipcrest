shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/team_ink.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool trousers=false;
uniform float buildup=0.;
varying vec3 pos;
varying vec3 axis;
void vertex(){
	pos=VERTEX;
	axis=NORMAL;
}
void fragment(){
	// Match warp and weft to the cut panels. Mesh relief carries the folds
	// through the printed numbers and around the contour of each sleeve.
	vec2 uv=printed ? UV : vec2(pos.x+pos.z*.67,pos.y+pos.z*.08);
	float mineral=texture(wear,uv*.87).r;
	float fleck=texture(wear,uv*3.8).r;
	float grain=clamp((fleck-.148)*45.,-.95,1.);
	vec2 yarn=uv*vec2(3910.,4750.);
	float pixel=max(fwidth(yarn.x),fwidth(yarn.y));
	float fine=1.-smoothstep(.94,3.1,pixel);
	float weave=fine*sin(yarn.x)*sin(yarn.y+.37*sin(yarn.x));
	float rib=sin(yarn.y*.31+.15*cos(yarn.x))*(1.-smoothstep(2.,7.,pixel));
	float flow=sin(uv.x*127.+uv.y*55.+mineral*6.);
	vec3 panel=printed ? print_color(uv,tint.rgb) : tint.rgb;
	float tension=1.-.16*(1.-COLOR.r);
	vec3 dye=panel*(.87+.106*grain+.22*weave+.06*rib+.037*flow);
	NORMAL_MAP=vec3(.5,.5,1.);
	if(printed){
		// Soft normal detail from the strands. Fade before the stitch pitch
		// becomes subpixel, to avoid a moving moire pattern on the back.
		vec2 thread=vec2(cos(yarn.x)*sin(yarn.y),sin(yarn.x)*cos(yarn.y));
		NORMAL_MAP=vec3(.5+.21*thread*fine,1.);
		NORMAL_MAP_DEPTH=.72;
	}
	float grit=smoothstep(.133,.171,mineral*.6+fleck*.4);
	float sides=.22+.31*abs(axis.x)+.39*max(0.,-axis.z);
	float cuffs=smoothstep(.15,.37,-pos.y)*(trousers?1.:.14);
	float dust=(.17+.83*grit)*(.037+buildup*(sides*(trousers?.81:.34)+.18*cuffs));
	ALBEDO=mix(dye,vec3(.31,.168,.072)*(1.+.32*grain),dust)*COLOR.rgb*tension;
	AO=.4+.6*COLOR.r;
	ROUGHNESS=clamp(.76+.055*grain-.07*weave,.54,.97);
	RIM=.116;
	RIM_TINT=.78;
	SPECULAR=.21;
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}
