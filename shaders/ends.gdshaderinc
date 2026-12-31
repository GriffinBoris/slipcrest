// Two values from 0 to 1 share a number, one for each end of a strip.
vec2 ends(float packed){
	float a=floor(packed/4096.);
	return vec2(a,packed-a*4096.)/4095.;
}
