shader_type spatial;
render_mode depth_draw_never, blend_mix;
#include "res://shaders/clouds.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 wakes[10];
uniform int wake_count = 0;
uniform float seconds;
varying vec3 world;
varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX.xz;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	vec2 p = local_pos;
	vec2 radius = p * vec2(1., 1.45);
	if (dot(radius,radius) > 148.*148.) discard;
	float raw = textureLod(scene_depth, SCREEN_UV, 0.).r;
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,raw,1.);
	float depth = max(0., (mat3(INV_VIEW_MATRIX)*(VERTEX-view_pos.xyz/view_pos.w)).y);
	vec2 q = p - vec2(.31,.09)*seconds;
	// Reuse the weather field at three independent wind scales. Filter
	// the short chop by footprint so distant water doesn't turn into lines.
	float swell = texture(cloud_cells,q*.034).r;
	vec2 fold = vec2(.77*q.x-.64*q.y,.64*q.x+.77*q.y);
	float a = texture(cloud_cells,fold*vec2(.095,.29)+swell*.16).r*2.-1.;
	float b = texture(cloud_cells,(p+vec2(.11,-.06)*seconds)*vec2(.39,.21)+.19*swell).r*2.-1.;
	float c = texture(cloud_cells,fold*vec2(.53,.93)+.03*vec2(b,a)).r*2.-1.;
	float near = 1.-smoothstep(15.,72.,length(VERTEX));
	vec2 slope = vec2(.091*a+.058*b+.071*c*near,.096*b-.021*a+.055*c*near);
	float churn = 0.;
	for (int i=0;i<wake_count;i++) {
		vec2 delta = p-wakes[i].xy;
		float speed = max(.01,length(wakes[i].zw));
		vec2 axis = wakes[i].zw/speed;
		float back = -dot(delta,axis);
		float side = dot(delta,vec2(-axis.y,axis.x));
		float width = .8+max(0.,back)*.29;
		float trail = smoothstep(-1.4,.4,back)*(1.-smoothstep(1.,min(20.,2.+speed*.75),back));
		float crest = abs(side)-width;
		float strength = trail*smoothstep(.5,11.,speed);
		churn += strength*(1.-smoothstep(.0,1.2,abs(crest+.44*b)));
		slope += axis*strength*.12*sin(crest*6.+a*3.)/(1.+2.*crest*crest);
	}
	vec3 n = normalize(vec3(slope.x,1.,slope.y));
	NORMAL = mat3(VIEW_MATRIX)*n;
	float fresnel = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
	float edge = 1.-smoothstep(.005,.067,depth);
	float foam = clamp(churn*(.45+.45*c+.36*a)+edge*smoothstep(.08,.73,a+b)*.53,0.,.95);
	vec3 water = mix(vec3(.056,.236,.19),vec3(.013,.093,.099),smoothstep(.0,.61,depth));
	water = mix(water,vec3(.19,.35,.42),fresnel*.44);
	ALBEDO = mix(water,vec3(.85,.91,.86),foam)*open_shade(world);
	ROUGHNESS = .256+.083*c*near+.35*foam;
	SPECULAR = .21;
	ALPHA = smoothstep(.001,.036,depth)*clamp(.15+.72*(1.-exp(-3.6*depth))+.32*fresnel+foam,.0,.96);
}
