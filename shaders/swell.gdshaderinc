// Matches Swell.At. Metres, radians, seconds. Nothing here knows the map.
// Still water over the bed, over the shallowest bed on the way here, over the
// same farther out, and how steeply the bed comes up.
struct Shoal {float depth,sill,pass,shelf;};
// How high a wave comes, how much of it the water holds, their ratio and whether
// it throws its lip.
struct Crest {float coming,high,over,curl;};
// Zero on a crest and growing behind it, its slope on the way out, the way itself
// and the share of the biggest wave that this one has.
struct Roll {float phase,pace,way,share;};
struct Swell {
	float level;
	// Metres of rise for each metre of run and side.
	vec2 slope;
	// White water, from 0 to 1, and the share of the wave that has broken.
	float spill,broken;
	// How far the front reaches ahead of the crest, over the height.
	float lap;
	Crest crest;
	Roll roll;
};

float limited(float wave,float most){
	float x=wave/most;
	x*=x; x*=x; x*=x;
	return wave/sqrt(sqrt(sqrt(max(0.,1.+x))));
}
// A front belongs to the crest behind it, which lies this far away over a bed that
// is deeper by the slope.
Crest shoaled(float wave,float height,Shoal bed,float ahead){
	float rise=bed.shelf*clamp(ahead,-height,2.*height),deep=min(bed.sill,bed.depth+.6)+rise,pass=bed.pass+rise;
	float holds=.02+.78*max(0.,deep);
	float coming=limited(wave*sqrt(sqrt(clamp(1.28*height/max(.1,deep),.3,1.6))),.02+.78*max(0.,pass));
	return Crest(coming,limited(coming,holds),coming/holds,
		smoothstep(.3,.48,12.49*bed.shelf/sqrt(max(.01,coming)))*smoothstep(1.2,2.2,coming));
}
// How far the lip has fallen, from 0 to 1 where it lands.
float fallen(Crest c){return clamp((c.over-1.)/.19,0.,1.);}
// How much of the wall still stands hollow behind it.
float hollow_of(Crest c){return c.curl*(1.-smoothstep(1.3,1.6,c.over));}

// How much of a wave one metre holds, in radians.
float pace_at(float run){return run>0.?.95/sqrt(max(0.,run+40.)):.1502;}

Roll roll_at(float run,float side,float t){
	float q=run>0.?sqrt(max(0.,run+40.)):6.3246+.0790569*run;
	float p=72.*t+1.9*q+.02*side+.35*sin(.011*side)+.25*sin(.019*side+1.);
	return Roll(p,pace_at(run),q,.55+.4*sin(.125*p+.9*sin(.0047*side)+.6*sin(p/24.))+.05*sin(.375*p+.05*side));
}
float bell_mean(float sharp){return inversesqrt(max(1e-6,TAU*(sharp-.25)));}

// The outline of a wave between two troughs: how sharp its back and its front are,
// its foot, the end of its front and what stretches it down to the trough.
struct Outline {float back,front,foot,toe,rise,width;};
// Grain is the narrowest front a mesh can hold, in metres. It holds no wavelets either
// where it is coarse.
Outline outline_of(Crest c,float k,float grain){
	float width=k*max(grain,c.high*mix(mix(1.5,.8,c.curl),.34,hollow_of(c)))+1e-6;
	float back=1.2+1.9*smoothstep(.85,1.15,c.over),front=1.2*pow(clamp(1./(width*width),1.2,120.)/1.2,smoothstep(.4,1.,c.over));
	float foot=exp(-2.*back),toe=exp(-2.*front);
	return Outline(back,front,foot,toe,(1.-foot)/(1.-toe),width);
}
// The share of a crest at this phase, one on top and next to nothing in the trough.
float crested(Outline o,float a){
	return a<0.?o.foot+o.rise*(exp(o.front*(cos(a)-1.))-o.toe):exp(o.back*(cos(a)-1.));
}
float still_of(Outline o){return .5*(bell_mean(o.back)+o.foot+o.rise*(bell_mean(o.front)-o.toe));}

Swell swell_at(float run,float side,Shoal bed,float height,float seconds,float grain){
	float t=mod(seconds,720.)*(TAU/720.),depth=bed.depth;
	Roll r=roll_at(run,side,t);
	float k=r.pace;
	float a=r.phase-TAU*round(r.phase/TAU);
	Crest c=shoaled(height*r.share,height,bed,-a/k*(1.-smoothstep(2.,3.,abs(a))));
	Outline o=outline_of(c,k,grain);
	float crest=crested(o,a);
	float wash=c.coming*(1.-smoothstep(0.,.4+.35*c.coming,abs(depth)));
	float cross_high=.14*min(1.5,c.high),cross_sea=95.*t+2.5*r.way+.013*side+2.1;
	vec2 chop=vec2(244.*t+.388*run+.248*side,356.*t+.904*run-.387*side);
	float fine=min(1.,height)*min(1.,.15+.41*max(0.,depth))*(1.-smoothstep(1.,3.,grain));
	Swell s;
	s.level=c.high*(crest-still_of(o))+wash*(.02+.16*crest)+cross_high*sin(cross_sea)+fine*dot(vec2(.05,.03),sin(chop));
	float rate=-sin(a)*(a<0.?o.front*(crest-o.foot+o.rise*o.toe):o.back*crest)*(c.high+.16*wash);
	vec2 wavelet=fine*vec2(.05,.03)*cos(chop);
	s.slope=vec2(rate*k+cross_high*cos(cross_sea)*1.3158*k+dot(wavelet,vec2(.388,.904)),
		rate*(.02+.00385*cos(.011*side)+.00475*cos(.019*side+1.))+dot(wavelet,vec2(.248,-.387)));
	float white=mix(smoothstep(.95,1.2,c.over),smoothstep(1.16,1.28,c.over),c.curl);
	white+=(1.-white)*(1.-smoothstep(2.,12.,run));
	s.broken=white*smoothstep(.05,.5,c.coming);
	float lap=o.width+.6*k;
	s.spill=s.broken*smoothstep(-2.2*lap,-.6*lap,a)*exp(-.55*max(0.,a))*(1.-smoothstep(2.4,3.14,a));
	s.lap=o.width/(k*c.high+1e-6);
	s.crest=c;
	s.roll=r;
	return s;
}
