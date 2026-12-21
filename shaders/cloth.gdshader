shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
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
	// Stitch and weave in panel space so the fabric moves with the rider.
	vec2 uv=vec2(pos.x+pos.z*.67,pos.y+pos.z*.08);
	float variance=texture(wear,uv*2.8).r;
	float grain=texture(wear,uv*11.).g;
	float pixel=max(length(dFdx(uv)),length(dFdy(uv)));
	float fine=1.-smoothstep(.0007,.0038,pixel);
	vec2 yarn=vec2(uv.x+uv.y,uv.y-uv.x)*vec2(1447.,1762.);
	float weave=fine*sin(yarn.x)*sin(yarn.y);
	float curl=pos.y*144.+pos.z*41.+pos.x*16.+variance*2.+sin(pos.y*58.+axis.x*3.);
	float folded=smoothstep(.55,.97,sin(curl))*(1.-smoothstep(.005,.022,pixel));
	// Fine paired piping, with a faint inset on the moving outside seam.
	float hem=abs(pos.z+pos.x*.08);
	float seam=(1.-smoothstep(.003,.006+pixel,hem))*smoothstep(.65,.88,abs(axis.x));
	seam*=1.-smoothstep(.002,.011,pixel);
	float stitch=seam*smoothstep(.4,.85,cos(pos.y*879.))*fine;
	vec3 dye=tint.rgb*pow(max(COLOR.rgb,vec3(.04)),vec3(1.2));
	dye*=.89+grain*.55+.16*weave-.175*folded-.23*seam;
	dye=mix(dye,vec3(.24,.16,.092),.39*stitch);
	// Dust and fines accumulate most heavily around the boots, knees
	// and the rear surface in the spray. High fabric folds wear paler.
	float grit=smoothstep(.04,.49,variance+.25*grain);
	float sides=.27+.32*abs(axis.x)+.28*max(0.,-axis.z);
	float cuffs=smoothstep(.15,.37,-pos.y)*(trousers?1.:.14);
	float dust=grit*(.067+buildup*(sides*(trousers?.69:.39)+.15*cuffs));
	ALBEDO=mix(dye,vec3(.31,.168,.072),dust);
	AO=.55+.45*COLOR.r;
	ROUGHNESS=clamp(.78+.094*variance-.035*weave+.054*folded,.54,.97);
	RIM=.14;
	RIM_TINT=.71;
	SPECULAR=.22;
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}
