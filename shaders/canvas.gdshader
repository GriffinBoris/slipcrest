shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define SHADED_GROUND .55
#define SUNLIT_GROUND vec3(.300,.262,.215)
#define THIN_CLOTH vec3(.40,.35,.27)
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
// Waxed cotton duck sewn from strips, after a few seasons outside. UV is in
// metres of cloth, V along the ridge. See tools/camp.py for the colour channels.
uniform vec4 accent:source_color=vec4(.80,.24,.08,1.);
uniform sampler2D grain:repeat_enable,filter_linear_mipmap_anisotropic;
const float STRIP=.874;
varying vec3 world;
varying float high;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	high=VERTEX.y;
	rim_visibility=ridge_visibility(world,high);
	// Only the free hems move, in slow gusts with a quick ripple on top.
	float gust=.5+.5*sin(world.x*.05-49.*breeze.x);
	float ripple=sin(world.z*2.3+world.x*1.7-355.*breeze.x)+.45*sin(world.z*5.9-836.*breeze.x);
	VERTEX+=NORMAL*COLOR.b*ripple*(.006+.016*gust)*length(wind_here(world.xz));
}

void fragment(){
	vec3 n=NORMAL;
	vec3 facing=mat3(INV_VIEW_MATRIX)*n;
	float footprint=max(length(dFdx(UV)),length(dFdy(UV)));
	float broad=texture(grain,UV*vec2(.21,.33)).r;
	float run=texture(grain,UV*vec2(.045,.61)+.37).g;
	float fine=texture(grain,UV*1.9).r;
	vec3 cloth=mix(vec3(.585,.525,.405),accent.rgb*.86,COLOR.r);
	// Sun bleaches the dye. Rain carries dust down each panel in streaks.
	cloth=mix(cloth,vec3(dot(cloth,vec3(.3,.6,.1)))*1.15+.02,.07+.16*broad*max(0.,facing.y));
	cloth*=.76+.24*broad+.20*fine;
	cloth=mix(cloth,cloth*vec3(.66,.56,.44),.62*smoothstep(.42,.74,run)*(.4+.6*fine));
	float dust=(1.-smoothstep(-.05,.75+.5*broad,high))*(.45+.55*fine);
	cloth=mix(cloth,vec3(.47,.31,.18),.80*dust);
	// A flat-felled seam joins the strips, with two rows of stitching.
	float across=(fract(UV.y/STRIP+.5)-.5)*STRIP;
	float lap=1.-smoothstep(.013,.013+max(.003,footprint),abs(across));
	float row=1.-smoothstep(.0014,.0014+max(.0012,footprint),abs(abs(across)-.010));
	float stitch=row*step(.35,fract(UV.x*190.))*(1.-smoothstep(.0012,.004,footprint));
	cloth*=1.-.15*lap-.34*stitch;
	// The weave shows only up close.
	vec2 thread=UV*1450.;
	float near=1.-smoothstep(.25,.9,footprint*1450.*.35);
	float weave=near*sin(thread.x*PI)*sin(thread.y*PI);
	cloth*=1.+.16*weave;
	vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
	vec3 r=cross(dy,n), s=cross(n,dx);
	float det=dot(dx,r);
	float h=.00045*lap+.0011*broad+.00042*fine+.00005*weave;
	vec3 bend=sign(det)*(dFdx(h)*r+dFdy(h)*s)/max(abs(det),1.e-7);
	NORMAL=normalize(n-clamp(bend,vec3(-.35),vec3(.35)));
	vec3 open=under_clouds(world);
	ALBEDO=cloth*mix(.55,1.,COLOR.g)*open;
	AO=COLOR.g*(FRONT_FACING?1.:.55);
	ROUGHNESS=.80-.12*broad;
	SPECULAR=.26;
}
