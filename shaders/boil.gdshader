shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_back,skip_vertex_transform,shadows_disabled;
// The water in the mouth of a vent. It boils ever harder, and before each throw it swells up
// into a clear blue dome, until that throw tears it open. The mesh is half a ball.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/white_water.gdshaderinc"
uniform float since; // Seconds since the outbreak, negative before it
uniform float wide;
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
varying vec2 at; // On the ball, from the middle to 1
varying float thick; // How far up on the ball
varying float torn;
varying vec3 light_at;

// It swells for a second before a throw at `t` 0.
float swell(float t){return smoothstep(-1.3,.2,t)*(1.-smoothstep(.3,1.,t));}
float bubbles(vec2 p){
	return .6*textureLod(cloud_cells,p*.17+vec2(.031,.052)*since,2.).r+.4*textureLod(cloud_cells,p*.39-vec2(.071,.043)*since+.31,2.).r;
}

void vertex(){
	at=VERTEX.xz;
	thick=VERTEX.y;
	float boil=smoothstep(-26.,-3.,since)*(1.-smoothstep(0.,1.,since)),dome=max(swell(since),max(.45*swell(since+9.5),.65*swell(since+4.6)));
	// It wobbles as a whole.
	float lump=.10*sin(2.3*at.x+3.7*since)+.09*sin(2.9*at.y-3.1*since+1.)+.07*sin(3.7*(at.x-at.y)+5.3*since);
	torn=max(max(smoothstep(.15,.95,since),smoothstep(-9.4,-8.8,since)*smoothstep(-7.4,-8.,since)),smoothstep(-4.5,-3.9,since)*smoothstep(-2.2,-3.,since));
	vec3 root=MODEL_MATRIX[3].xyz;
	float reach=wide*(.45+.25*boil+.45*dome)*(1.+.5*lump);
	vec3 p=root+vec3(at.x*reach,thick*wide*(.04+.10*boil+.62*dome)*(1.+1.6*lump)+.5*wide*boil*max(0.,lump)*thick,at.y*reach);
	light_at=open_shade(p);
	NORMAL=mat3(VIEW_MATRIX)*normalize(vec3(at.x,thick*(.35+1.2*(1.-dome)),at.y));
	VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
}

void fragment(){
	// Bubbles bulge everywhere.
	float here=bubbles(at),fine=bubbles(at*3.1+.6);
	vec2 slope=vec2(bubbles(at+vec2(.08,0.)),bubbles(at+vec2(0.,.08)))-here+.35*(vec2(bubbles(at*3.1+vec2(.67,.6)),bubbles(at*3.1+vec2(.6,.67)))-fine);
	vec3 n=normalize(NORMAL-mat3(VIEW_MATRIX)*vec3(slope.x,0.,slope.y)*5.);
	vec3 mirror=mat3(INV_VIEW_MATRIX)*reflect(-VIEW,n),foam=vec3(.60,.65,.69)*light_at;
	float edge=1.-max(0.,dot(n,VIEW)),shine=pow(max(0.,dot(mirror,key_ray)),120.);
	vec4 look=over(vec4(vec3(.04,.22,.29)*light_at,.60+.30*thick),foam,(.05+.35*smoothstep(.2,.9,mirror.y)+.5*edge*edge*edge)*smoothstep(-.1,.3,mirror.y));
	// Steam breaks through in white patches, and at its foot it foams.
	look=over(look,foam,.8*smoothstep(.55,.68,.35*here+.65*fine+.18*torn+.09*smoothstep(.45,0.,thick)));
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	look.a*=smoothstep(0.,.18,thick)*clamp((VERTEX.z-ground.z/ground.w)/(.12*wide),0.,1.)*(1.-smoothstep(.35,1.,torn+here-.5));
	ALBEDO=look.rgb;
	ALPHA=look.a;
	NORMAL=n;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(.35,shine,0.);
}
