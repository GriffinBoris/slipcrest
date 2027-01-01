shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,specular_disabled;
// White water where a fall goes into its pool. It boils up around the foot and drifts off
// to all sides, thins out into nets and patches and is gone before it gets to the shore.
// The mesh lies on the pool. UV is the place in metres from the middle of the foot, aside
// and away from the wall, UV2 how deep the water is.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform float clock; // Starts again every 1024 seconds
uniform float half_wide;
varying vec3 light_at;

void vertex(){ light_at=open_shade((MODEL_MATRIX*vec4(VERTEX,1.)).xyz); }
// One generation of foam: born at the foot, it goes outward with its pattern for a while.
vec2 patch_(vec2 p,vec2 way,float turns,float salt){
	float age=fract(turns);
	vec2 q=p-way*(5.5*age)+floor(turns)*vec2(3.7,1.9)+salt;
	q+=.7*vec2(field(q*.05+.3),field(q*.05+.7));
	float net=1.-2.6*abs(field(q*.11)-.47)-1.3*abs(field(q*.29+.4)-.47),fine=field(q*.62);
	return vec2(.62*net+.38*fine,smoothstep(0.,.3,age)*smoothstep(1.,.7,age));
}
void fragment(){
	vec2 p=UV;
	// Away from the line where the water goes in.
	vec2 off=vec2(p.x-clamp(p.x,-half_wide,half_wide),p.y);
	float far=length(off);
	vec2 way=far>.01?off/far:vec2(0.,1.);
	// Gusts of it get farther than the rest, so it has no round rim.
	far=max(0.,far+7.*(field(p*.06+vec2(.2,-clock*.0625))-.47)+2.5*(field(p*.21+vec2(.6,-clock*.125))-.47));
	float turns=clock/8.;
	vec2 a=patch_(p,way,turns,0.),b=patch_(p,way,turns+.5,17.);
	float foam=(a.x*a.y+b.x*b.y)/max(.001,a.y+b.y);
	float boil=field(p*.17+vec2(0.,-clock*.375))*.5+field(p*.41+vec2(clock*.25,-clock*.5))*.5;
	foam=mix(foam,.55+.9*(boil-.35),smoothstep(4.,1.,far));
	float need=mix(.20,.92,smoothstep(.5,9.,far));
	float cover=smoothstep(need,need+.30,foam)*smoothstep(13.,6.,far)*smoothstep(.02,.45,UV2.x);
	if(cover<.01)discard;
	ALBEDO=vec3(.62,.68,.71)*bounded(light_at)*(.80+.35*boil);
	ALPHA=.75*cover;
	NORMAL=mat3(VIEW_MATRIX)*unit(vec3((boil-.47)*.8,1.,(foam-.5)*.5),vec3(0.,1.,0.));
	ROUGHNESS=1.;
}
