shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.150,.118,.086)
#include "res://shaders/ridge_light.gdshaderinc"
// Black feathers. UV runs across each vane and along its shaft. Barbs slope
// back from the shaft and turn the sky's light blue at the edge. The small
// feathers of the body carry no vane and use soft tufts.
varying vec3 at;

void vertex(){
	at=VERTEX;
	rim_visibility=ridge_visibility((MODEL_MATRIX*vec4(VERTEX,1.)).xyz,1.);
}

void fragment(){
	vec3 plume=pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
	float tufts=texture(cloud_cells,vec2(at.z*3.1+.7*at.y,3.7*at.y+2.9*abs(at.x))).r;
	if(UV.y>=0.){
		float barbs=.5+.5*sin((UV.y*17.-abs(UV.x)*2.2)*6.28+tufts*3.);
		barbs=mix(.5,barbs,clamp(1.4-fwidth(UV.y)*30.,0.,1.));
		float shaft=1.-smoothstep(.03,.10,abs(UV.x));
		plume*=.80+.34*barbs*tufts+.55*shaft*(1.-UV.y);
		// Sun and sand bleach the trailing edge of a worn feather.
		plume=mix(plume,vec3(.082,.060,.043),.55*smoothstep(.62,1.,abs(UV.x)*.7+.4*UV.y)*tufts);
	}
	else {
		// Small feathers lie over each other like scales, tips toward the tail.
		vec2 lie=vec2(atan(at.x,at.y+.03)*5.,at.z*62.);
		float row=floor(lie.y);
		vec2 scale=vec2(fract(lie.x+.5*mod(row,2.))-.5,fract(lie.y));
		float rim=smoothstep(.30,.52,length(vec2(scale.x*.9,1.-scale.y)*vec2(1.,.62)));
		rim=mix(rim,.5,clamp(fwidth(lie.y)*1.4-.2,0.,1.));
		plume*=.50+.62*tufts+.46*rim;
	}
	// On the rim of a tiny far shape NORMAL can be longer than one.
	float edge=clamp(1.-dot(NORMAL,VIEW),0.,1.);
	ALBEDO=bounded(plume+vec3(.007,.010,.021)*edge*edge);
	ROUGHNESS=mix(.40,.62,tufts);
	SPECULAR=.42;
}
