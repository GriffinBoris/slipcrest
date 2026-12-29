shader_type sky;
// No camera-dependent cloud intersection in the two photographic skies or
// the dust storm. Avoid invalidating a shared reflection map as views move.
#include "res://shaders/skyline.gdshaderinc"
uniform sampler2D afternoon : filter_linear_mipmap, repeat_enable;

void sky(){
	vec3 dir=EYEDIR;
	float phi=atan(dir.x,dir.z);
	float alt=asin(clamp(dir.y,-1.,1.));
	vec2 uv=vec2(.60+(phi-bearing)/TAU,.5-alt/PI);
	float chord=length(dir-solar);
	vec3 col;
	vec3 floor_color=vec3(.40,.215,.112);
	if(climate==3){
		// The bearing wraps behind the rider. Fix the mip or a seam shows.
		vec3 env=textureLod(clouds,uv,0.).rgb;
		float glow=exp(-chord*3.2);
		vec3 dust=mix(vec3(.544,.255,.088),vec3(.385,.203,.123),smoothstep(.04,.678,alt));
		col=dust+vec3(1.,.604,.295)*(.76*glow+.53*exp(-chord*17.));
		col+=(env.r/(1.+env.r))*vec3(.21,.123,.071)*smoothstep(.025,.31,alt);
	}else{
		// Align the photographic sky to the exact solar azimuth. Preserve
		// the horizon and map the measured solar elevation to each preset.
		float amber=float(climate);
		float sun_alt=max(.06,asin(clamp(solar.y,0.,1.)));
		float theta=max(0.,alt);
		float height=theta<sun_alt ? .1595*theta/sun_alt : .1595+(theta-sun_alt)*(1.4113/(1.5708-sun_alt));
		vec2 coords=vec2(.6001+(phi-bearing)/TAU,.5-height/PI);
		vec3 daylight_sample=textureLod(afternoon,coords,.23).rgb;
		vec3 air=mix(vec3(.654,.819,1.08),vec3(1.12,.723,.457),amber);
		vec3 blue=vec3(.088,.197,.357);
		float rim=pow(max(dot(solar,dir),0.),8.);
		vec3 high=mix(vec3(.83,.96,1.09),vec3(.82,.734,.70),amber);
		vec3 film=min(vec3(5.),daylight_sample*high*1.36);
		film=mix(film,blue,.64*smoothstep(.025,.52,theta));
		// Late in the day only the low air turns to gold. Overhead stays blue.
		vec3 late=mix(vec3(1.02,.70,.47),vec3(.74,.80,.96),smoothstep(.10,.72,theta+.16*(1.-rim)));
		film*=mix(vec3(.76,.86,.957),late,amber);
		film+=amber*vec3(.287,.103,.052)*exp(-theta*4.);
		// Cumulus from the second plate. Key it by colour, not brightness, so the
		// shaded bellies come across with the lit rims. Clear sky reddens towards
		// the horizon, and the key follows that measured curve.
		vec2 cloud_uv=vec2(uv.x+.093,.5-theta/PI);
		vec3 cumulus=textureLod(daylight,cloud_uv,0.).rgb;
		float clear_ratio=.33+.5*exp(-7.*theta);
		float cloud=smoothstep(clear_ratio+.05,clear_ratio+.31,cumulus.r/max(.001,cumulus.b));
		cloud*=smoothstep(.012,.085,theta);
		float lit=smoothstep(.20,.78,cumulus.g);
		vec3 body=mix(vec3(1.02,1.13,1.29),vec3(1.98,1.91,1.80),lit);
		body=mix(body,mix(vec3(.93,.80,.86),vec3(2.12,1.32,.74),lit),amber);
		// Vapour in front of the sun only ever adds to the glare.
		vec3 vapour=max(min(cumulus*body,vec3(2.1)),film*.97*smoothstep(.62,.93,dot(solar,dir)));
		film=mix(film,vapour,cloud*.93);
		vec3 haze_color=mix(air,vec3(1.83,1.33,.77),rim*.89);
		col=mix(film,haze_color,exp(-theta*13.5)*.75);
		col+=vec3(1.,.751,.472)*(.48*exp(-chord*4.)+.82*exp(-chord*18.));
		col+=vec3(10.,7.,4.5)*(1.-smoothstep(.0043,.0062,chord));
		vec3 peaks=skyline(col,dir,phi,alt,solar,amber*.45,0.);
		col=mix(col,peaks,.725*(1.-.33*rim));
		floor_color=mix(vec3(.46,.295,.154),vec3(.222,.130,.087),amber);
	}
	COLOR=mix(floor_color,min(col,vec3(16.)),smoothstep(-.31,-.045,alt));
}
