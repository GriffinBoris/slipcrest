#include "res://shaders/chances.gdshaderinc"
// How hard a vent pushes, from 0 to 1, by the seconds since its outbreak and how long that
// lasts. The machines feel the same in Geyser.cs.
uniform vec3 temper=vec3(.07,3.7,1.); // The share of its push that surges, the pace of that, and the strength of the spurts
float spurt(float t,float long_){return t>0.&&t<long_?sin(PI*t/long_):0.;}
float push_at(float t,float lasts){
	float outbreak=smoothstep(0.,1.4,t)*(1.-smoothstep(.6*lasts,lasts,t))*(1.-temper.x*(1.-cos(temper.y*t)));
	return max(outbreak,temper.z*max(.34*spurt(t+9.5,1.8),.5*spurt(t+4.6,2.)));
}
// How hard the water in the mouth boils, from 0 to 1. It swells for two seconds before each throw.
float swelling(float t){return smoothstep(-1.9,-.1,t)*(1.-smoothstep(.2,1.,t));}
float boil_at(float t){return max(.4*smoothstep(-26.,-3.,t)*(1.-smoothstep(0.,1.,t)),max(swelling(t),max(.6*swelling(t+9.5),.75*swelling(t+4.6))));}
