// Sunlight through the leaves of a plant, for its mesh and its far form alike.
// The shadow map ends within a hundred metres. This estimate reaches any
// distance: how much of the crown lies between a point and the sun, and how far
// the point sits below the tops of the trees around it.
#include "res://shaders/stand_forms.gdshaderinc"
float crown_sun(int id,vec3 at,vec2 stretch,float close_by,vec3 sun){
	vec3 radius=vec3(FORM_SIZE[id].x*.80*stretch.x,FORM_CROWN[id].y*stretch.y,FORM_SIZE[id].x*.80*stretch.x);
	vec3 q=(at-vec3(0.,FORM_CROWN[id].x*stretch.y,0.))/radius;
	vec3 l=sun/radius;
	float a=dot(l,l);
	float b=dot(q,l);
	float h=b*b-a*(dot(q,q)-1.);
	float path=h>0.?max(0.,(sqrt(max(0.,h))-b)/a):0.;
	// A large crown is no denser than a small bush, relative to its size.
	path/=radius.x;
	float depth=max(0.,1.-at.y/(FORM_SIZE[id].z*1.9*stretch.y));
	return .10+.90*exp(-1.25*path-1.5*close_by*depth/max(.35,sun.y));
}
