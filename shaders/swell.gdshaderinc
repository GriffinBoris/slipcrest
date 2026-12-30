// Matches Swell.Level. Metres, radians, seconds. Nothing here knows the map.
struct Swell {
	float level;
	// Metres of rise for each metre of run and side.
	vec2 slope;
	// White water, from 0 to 1, and the share of the wave that has broken.
	float spill, broken;
	// Zero on a crest, and growing as the back of it passes.
	float phase;
};

// Soft rounds the crest off for a mesh too coarse to hold it.
Swell swell_at(float run, float side, float depth, float height, float seconds, float soft) {
	float t = mod(seconds,720.)*(TAU/720.);
	float q = run>0. ? sqrt(run+60.) : 7.746+.06455*run;
	float dq = run>0. ? .5/q : .06455;
	float p = 80.*t+3.005*q+.006*side+.35*sin(.011*side)+.25*sin(.019*side+1.);
	float set = .62+.38*sin(.125*p+.9*sin(.0047*side)+.6*sin(.0375*p));
	float coming = height*set*sqrt(sqrt(3./clamp(depth,1.5,9.)));
	float over = coming/(.02+.78*max(0.,depth));
	over *= over;
	over *= over;
	float broken = over/(1.+over), high = coming/sqrt(sqrt(1.+over));
	float front = (.15+.7*broken)*(1.-.8*soft);
	float lean = p-front*(1.-cos(p)), sharp = 1.2+1.9*broken*(1.-.6*soft);
	float crest = exp(sharp*(cos(lean)-1.));
	float cross_sea = 105.*t+3.945*q+.013*side+2.1;
	vec2 chop = vec2(244.*t+.388*run+.248*side,356.*t+.904*run-.387*side);
	float fine = min(1.,height)*min(1.,.15+.41*max(0.,depth));
	float wash = coming*(1.-smoothstep(0.,.4+.35*coming,abs(depth)));
	Swell s;
	s.level = high*(crest-.535+.0958*sharp+.14*sin(cross_sea))+fine*dot(vec2(.05,.03),sin(chop))+wash*(.02+.16*crest);
	float rate = -sharp*sin(lean)*crest*(1.-front*sin(p))*(high+.16*wash);
	vec2 wavelet = fine*vec2(.05,.03)*cos(chop);
	s.slope = vec2(rate*3.005*dq+high*.14*cos(cross_sea)*3.945*dq+dot(wavelet,vec2(.388,.904)),
		rate*(.006+.00385*cos(.011*side)+.00475*cos(.019*side+1.))+dot(wavelet,vec2(.248,-.387)));
	float after = lean-TAU*round(lean/TAU);
	broken += (1.-broken)*(1.-smoothstep(2.,12.,run));
	s.broken = broken*smoothstep(.05,.5,coming);
	s.spill = s.broken*smoothstep(-1.1,-.35,after)*exp(-.55*max(0.,after))*(1.-smoothstep(2.4,3.14,after));
	s.phase = p;
	return s;
}
