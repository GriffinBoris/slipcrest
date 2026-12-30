shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.150,.118,.086)
#include "res://shaders/ridge_light.gdshaderinc"
// Short summer coat. Hairs lie back along the body, so the markings, dust and
// sheen are drawn out along it and the outline catches a soft edge of light.
varying vec3 at;

void vertex(){
	at=VERTEX;
	rim_visibility=ridge_visibility((MODEL_MATRIX*vec4(VERTEX,1.)).xyz,1.);
}

void fragment(){
	vec2 lie=vec2(at.z+.35*at.y,1.7*at.y+1.3*abs(at.x));
	float patches=texture(cloud_cells,lie*vec2(.33,.41)+.2).r;
	float locks=texture(cloud_cells,lie*vec2(1.3,5.2)).r;
	float hair=texture(cloud_cells,lie*vec2(5.1,23.)).r;
	vec3 coat=pow(COLOR.rgb,vec3(2.2));
	coat*=.62+.34*patches+.26*locks+.24*hair;
	// Sand clings to the belly, the knees and anywhere the animal has lain.
	float dust=smoothstep(.44,.70,patches+.22*(locks-.5))*mix(.07,.34,smoothstep(.03,.30,coat.g));
	ALBEDO=mix(coat,vec3(.43,.285,.165)*(.8+.4*hair),dust);
	float relief=.0021*locks+.0012*hair+.006*patches;
	vec3 u=dFdx(VERTEX),v=dFdy(VERTEX);
	vec3 r=cross(v,NORMAL),s=cross(NORMAL,u);
	float det=dot(u,r);
	vec3 slope=sign(det)*(dFdx(relief)*r+dFdy(relief)*s)/max(abs(det),1e-8);
	NORMAL=normalize(NORMAL-clamp(slope,vec3(-.35),vec3(.35)));
	float edge=1.-max(0.,dot(NORMAL,VIEW));
	ALBEDO*=1.+.34*edge*edge*edge;
	ROUGHNESS=.88-.12*locks;
	SPECULAR=.16;
}
