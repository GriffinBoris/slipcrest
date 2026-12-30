shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/team_ink.gdshaderinc"
#include "res://shaders/silhouette.gdshaderinc"
#include "res://shaders/grime.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 tint:source_color;
uniform sampler2D wear:source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool trousers=false;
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
	float tension=1.-.39*(1.-COLOR.r);
	// Stretch-knit perforations and a different weave angle on each panel.
	vec2 st=(pos.xy+vec2(.57,-.14)*pos.z)*vec2(324.,258.);
	st.x+=.5*mod(floor(st.y),2.);
	vec2 holes=fract(st)-.5;
	float w=length(fwidth(pos))*210.;
	float pore=(1.-smoothstep(.105,.272,length(holes)))*(1.-smoothstep(.34,1.15,w));
	float fuzz=texture(wear,vec2(pos.x*.83+pos.z,pos.y*6.81)).g;
	float fold=clamp((fuzz-.094)*12.,-.54,1.);
	panel*=.93+.10*fold-.45*pore;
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
	Grime g=gather(pos,axis,COLOR.r);
	float dust=(.13+.87*grit)*((trousers?.11:.038)+g.dust*(sides*(trousers?.81:.34)+.18*cuffs));
	dye=mix(dye,vec3(.31,.168,.072)*(1.+.32*grain),dust);
	float rough=clamp(.76+.055*grain-.07*weave,.54,.97);
	float metallic=0.;
	float shine=.11;
	soak(g,1.,dye,rough,metallic,shine);
	ALBEDO=dye*COLOR.rgb*tension;
	AO=.155+.845*COLOR.r;
	AO_LIGHT_AFFECT=.51;
	// Preserve the base compression folds. Perturb the surface across the
	// stretched knit instead of pumping contrast into the print.
	vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
	vec3 u=cross(dy,NORMAL),v=cross(NORMAL,dx);
	float det=dot(dx,u);
	float h=grain*.000109+weave*.000052+fold*.00036-.00026*pore;
	vec3 gradient=sign(det)*(dFdx(h)*u+dFdy(h)*v)/max(abs(det),1.e-8);
	float edge=outline(normalize(NORMAL));
	NORMAL=inside_outline(raised(normalize(NORMAL-clamp(gradient,vec3(-.19),vec3(.19))),VERTEX,g.height),VIEW,edge);
	ROUGHNESS=rough;
	RIM=.056;
	RIM_TINT=.78;
	SPECULAR=shine;
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}
