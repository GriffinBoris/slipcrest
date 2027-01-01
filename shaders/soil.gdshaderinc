// One piece of soil as it flies, and the light on it. Shared by the body of a plume and by what
// has come loose from it, so a piece that leaves the one for the other looks the same.
varying float relief; // How far a piece is lit by its own shape

// `off` is where we are, in pixels from the middle of a piece, and `rim` how many there are
// from there to its edge. a and b are chances. Returns how much it hides here and how far its
// surface leans to the right and up. A grain of sand is a ball, other soil breaks into crumbs
// of two faces and mud tears into blobs. None reaches farther than REACH rims.
const float REACH=1.35;
vec3 piece(vec2 off,float rim,float a,float b,float crumbly,float goo){
	float far=length(off),shaped=crumbly*smoothstep(1.,2.2,rim);
	if(shaped<=0.) return vec3(clamp(rim-far+.5,0.,1.),0.,0.);
	float turn=(a+b)*TAU,s=sin(turn),t=cos(turn);
	vec2 q=vec2(off.x*t-off.y*s,off.x*s+off.y*t),c=vec2(q.x+.35*q.y,q.y*(1.05+.6*b));
	float crumb=max(abs(c.x),.75*(abs(c.x)+abs(c.y)));
	// A blob pulls a smaller one behind it. The neck between them is thick, thin or torn.
	float body=length(q+vec2(.35*rim,0.))-.8*rim,tail=length(q-vec2(.62+.28*a,.5*b-.25)*rim)-(.16+.24*b)*rim,neck=.45*rim;
	float join=max(neck-abs(body-tail),0.)/neck,blob=min(body,tail)-.25*neck*join*join+rim;
	float edge=mix(crumb,blob,goo),face=clamp(c.x-.6*(b-.5)*rim,-1.,1.);
	vec2 lean=vec2(off.x,-off.y)*(mix(.5,1.,goo)/rim)+(.55*face*(1.-goo))*vec2(t,s);
	return vec3(clamp(rim-mix(far,edge,shaped)+.5,0.,1.),lean*shaped);
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	float lit=.32+through*BACKLIGHT.r;
	lit=mix(lit,.18+.80*max(0.,dot(NORMAL,LIGHT)),relief);
	// Sunlight that enters beside a shadow scatters into it. A lamp must not do that, or
	// it would light soil outside its beam.
	float reach=LIGHT_IS_DIRECTIONAL ? .14+.86*mix(ATTENUATION,sqrt(max(0.,ATTENUATION)),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*reach;
}
