// Two values from 0 to 1 share a number, one for each end of a strip.
vec2 ends(float packed){
	float a=floor(packed/4096.);
	return vec2(a,packed-a*4096.)/4095.;
}
// Four coarse ones: the size of a grain, then how sticky, flat and hard the pieces are.
vec4 quarters(float packed){
	return floor(mod(vec4(packed/262144.,packed/4096.,packed/64.,packed),64.))/63.;
}
