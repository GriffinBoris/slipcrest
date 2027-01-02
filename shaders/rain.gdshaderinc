// The showers over the island, as Shower.cs in the simulation has them. Each matrix holds one
// that falls or still dries. First its way, the seconds it takes for a metre and how long it
// falls. Then its middle, one over half its width and how hard it falls. The rest is the dust storm
// that comes next: way, birth, phase, middle and half width. No rain falls where that will pass.
#ifndef RAIN
#define RAIN
global uniform mat4 shower_a;
global uniform mat4 shower_b;
global uniform mat4 shower_c;
global uniform vec4 shower_ages;   // Seconds since each began in the middle of the island, then how many there are.
global uniform float shower_gloom;  // How far the cloud over the riders has shut out the one sun that all share.

// How long ago the first drop fell on a point, how many millimetres an hour it comes to there, and the
// share that dries up on its way down.
vec3 shower_at(mat4 s,float began,vec2 p){
	float along=dot(p,s[0].xy),side=abs(dot(p,vec2(s[0].y,-s[0].x))-s[1].x)*s[1].y;
	float strong=s[1].z*(1.-smoothstep(.15,1.,side))*(1.-smoothstep(3100.,4300.,abs(along)));
	float way=dot(p,s[2].xy),aside=dot(p,vec2(s[2].y,-s[2].x))-s[3].x-180.*sin(way*.0013+s[2].w);
	way-=s[2].z;
	float dry=smoothstep(-600.,0.,way)*(1.-smoothstep(3400.,4000.,way))*(1.-smoothstep(0.,600.,abs(aside)-s[3].y));
	return vec3(began-along*s[0].z,strong,dry);
}
// Millimetres that are left of it in ground that dries in so many seconds.
float shower_kept(mat4 s,float began,vec2 p,float life){
	vec3 here=shower_at(s,began,p);
	float long_for=s[0].w,gone_by=here.x;
	if(gone_by<=0. || gone_by>=long_for+life)return 0.;
	float a=max(0.,(gone_by-life)/long_for),b=min(1.,gone_by/long_for),now=1.-gone_by/life,q=long_for/life;
	float aa=a*a*a,bb=b*b*b;
	float sum=bb*(1./3.+b*(-.5+.2*b))-aa*(1./3.+a*(-.5+.2*a));
	float moment=bb*b*(.25+b*(-.4+b/6.))-aa*a*(.25+a*(-.4+a/6.));
	float square=bb*b*b*(.2+b*(-1./3.+b/7.))-aa*a*a*(.2+a*(-1./3.+a/7.));
	return max(0.,16.*(now*now*sum+2.*now*q*moment+q*q*square)*long_for/3600.)*here.y*(1.-here.z);
}
float rain_kept(vec2 p,float life){
	if(shower_ages.w<.5)return 0.;
	float sum=shower_kept(shower_a,shower_ages.x,p,life);
	if(shower_ages.w>1.5)sum+=shower_kept(shower_b,shower_ages.y,p,life);
	if(shower_ages.w>2.5)sum+=shower_kept(shower_c,shower_ages.z,p,life);
	return sum;
}
// How wet so much water makes a surface, from 0 to 1.
float rain_wets(float millimetres){return 1.-exp(-millimetres/.15);}

// For what stands on the ground. Water in its pores swallows light, and a film of it shines. Between
// the corners of a thin triangle the wetness can come out far beyond one.
float drenched(vec2 p,float life){return shower_ages.w<.5?0.:rain_wets(rain_kept(p,life));}
#define DRENCH(wet,dark,shine) {float drench=clamp(wet,0.,1.);ALBEDO*=mix(1.,dark,drench);ROUGHNESS=mix(ROUGHNESS,.40,(shine)*drench);SPECULAR=mix(SPECULAR,.46,(shine)*drench);}

// Millimetres an hour that fall on a point now, or through the air so high above it.
float shower_rate(mat4 s,float began,vec2 p,float high){
	vec3 here=shower_at(s,began,p);
	float u=clamp(here.x/s[0].w,0.,1.);
	return here.y*(1.-here.z*(1.-smoothstep(90.,560.,high)))*16.*u*u*(1.-u)*(1.-u);
}
float rain_rate(vec2 p){
	if(shower_ages.w<.5)return 0.;
	float sum=shower_rate(shower_a,shower_ages.x,p,0.);
	if(shower_ages.w>1.5)sum+=shower_rate(shower_b,shower_ages.y,p,0.);
	if(shower_ages.w>2.5)sum+=shower_rate(shower_c,shower_ages.z,p,0.);
	return sum;
}
// The rings that drops draw on still water, as the slope of its surface. Each has a place of its
// own in a loose grid, and comes back somewhere else. Grain is the width of a pixel in metres.
vec2 rain_rings(vec2 p,float rate,float grain){
	float fine=1.-smoothstep(.006,.03,grain);
	if(rate<.2 || fine<=0.)return vec2(0.);
	vec2 sum=vec2(0.);
	for(int i=0;i<3;i++){
		vec2 q=p*(3.1+1.3*float(i))+23.7*float(i),cell=floor(q);
		uvec3 v=uvec3(ivec3(ivec2(cell),i))*uvec3(1597334673u,3812015801u,2798796415u);
		uint n=v.x^v.y^v.z;
		float turn=1.7*shower_ages.x+float(n>>16u)/65536.;
		n=(n^uint(int(floor(turn))))*2654435769u;
		n=(n^(n>>15u))*2246822519u;
		vec3 seat=vec3(uvec3(n&1023u,n>>10u&1023u,n>>20u&1023u))/1023.;
		if(seat.z>1.-exp(-.03*rate))continue;
		vec2 off=q-cell-.3-.4*seat.xy;
		float old=fract(turn),far=length(off),front=(far-.30*old)/.045;
		sum+=off/max(far,1e-3)*front*exp(-front*front)*(1.-old)*(1.-old);
	}
	return .55*fine*sum;
}
// The cloud that a shower falls from reaches farther than the rain. X and Y are a point in its outline, a
// circle of one around the middle. Z is how dark it is there, from 0 to 1, as Shower.Cover.
vec3 shower_cloud(mat4 s,float began,vec2 p){
	float halfway=began-.5*s[0].w;
	vec2 at=vec2((halfway-dot(p,s[0].xy)*s[0].z)/(.5*s[0].w+30.),(dot(p,vec2(s[0].y,-s[0].x))-s[1].x)*s[1].y/.95);
	return vec3(at,clamp(s[1].z/90.,.3,1.)*(1.-smoothstep(3600.,5600.,abs(halfway)/s[0].z))*(1.-smoothstep(.62,1.,length(at))));
}
float rain_cloud(vec2 p){
	if(shower_ages.w<.5)return 0.;
	float dark=shower_cloud(shower_a,shower_ages.x,p).z;
	if(shower_ages.w>1.5)dark=max(dark,shower_cloud(shower_b,shower_ages.y,p).z);
	if(shower_ages.w>2.5)dark=max(dark,shower_cloud(shower_c,shower_ages.z,p).z);
	return dark;
}
#endif
