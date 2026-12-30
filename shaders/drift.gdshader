shader_type spatial;
render_mode depth_draw_never;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.365,.395,.435)
#include "res://shaders/ridge_light.gdshaderinc"
// Sand banked against a wall. Where it runs out, the last grains lie scattered
// over whatever ground is there.
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
varying vec3 world;
varying float high;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	high=VERTEX.y;
	rim_visibility=ridge_visibility(world,high);
}

void fragment(){
	float broad=texture(grain,world.xz*.11+world.y*.13).r;
	float fine=texture(grain,UV*1.7).r;
	float speck=texture(grain,UV.yx*4.3).g;
	ALPHA=smoothstep(-.02,.075,high+.07*(fine-.5)+.05*(speck-.5));
	ALBEDO=COLOR.rgb*(.74+.52*fine)*(.86+.28*broad)*mix(.80,1.,COLOR.a)*under_clouds(world);
	AO=COLOR.a;
	ROUGHNESS=.96;
	SPECULAR=.32;
}
