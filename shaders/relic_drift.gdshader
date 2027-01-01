shader_type spatial;
render_mode depth_draw_never;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.365,.385,.40)
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/foothold.gdshaderinc"
// Loose ground banked against a landmark. The wear in UV2 is how much of it is
// left, so its last grains lie scattered over whatever ground is there. Vertex colour
// is the ground's own.
uniform float bright=.95;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
varying vec3 world;
varying vec3 cloudy;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	FIND_FOOT(world)
	cloudy=under_clouds(world);
	rim_visibility=ridge_visibility(world,VERTEX.y);
}

void fragment(){
	float broad=texture(grain,world.xz*.083+world.y*vec2(.11,.07)).r;
	float fine=texture(grain,UV*1.7).r;
	float speck=texture(grain,UV.yx*4.3).g;
	ALPHA=smoothstep(.0,.45,UV2.y*1.35-.35+.55*(fine-.5)+.45*(speck-.5))*smoothstep(0.,.12,UV2.y);
	ALBEDO=bounded(bright*COLOR.rgb*(.78+.44*fine)*(.88+.24*broad)*mix(.75,1.,COLOR.a)*mix(1.,.5,soak.x)*cloudy);
	AO=clamp(COLOR.a,0.,1.);
	ROUGHNESS=mix(.96,.6,soak.x);
	SPECULAR=.3;
}
