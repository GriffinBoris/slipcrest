#include "res://shaders/chances.gdshaderinc"
// How hard a vent pushes, from 0 to 1, by the seconds since its outbreak and how long that
// lasts. The machines feel the same in Geyser.cs.
float spurt(float t,float long_){return t>0.&&t<long_?sin(PI*t/long_):0.;}
float push_at(float t,float lasts){
	float outbreak=smoothstep(0.,1.4,t)*(1.-smoothstep(.6*lasts,lasts,t))*(.93+.07*sin(3.7*t));
	return max(outbreak,max(.34*spurt(t+9.5,1.8),.5*spurt(t+4.6,2.)));
}
