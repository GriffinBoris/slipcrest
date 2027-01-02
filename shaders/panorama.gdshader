shader_type sky;
// No camera-dependent cloud intersection in the two photographic skies or
// the dust storm. Avoid invalidating a shared reflection map as views move.
uniform vec3 solar;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float bearing = .785398;
uniform int climate;
#include "res://shaders/cumulus.gdshaderinc"
uniform sampler2D afternoon : filter_linear_mipmap, repeat_enable;
#include "res://shaders/overcast.gdshaderinc"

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
		vec3 air=mix(vec3(.44,.741,1.16),vec3(1.12,.723,.457),amber);
		vec3 blue=mix(vec3(.024,.162,.522),vec3(.088,.197,.357),amber);
		float rim=pow(max(dot(solar,dir),0.),8.);
		vec3 high=mix(vec3(.622,.896,1.218),vec3(.82,.734,.70),amber);
		vec3 film=min(vec3(5.),daylight_sample*high*1.36);
		film=mix(film,blue,mix(.83,.64,amber)*smoothstep(.025*amber,mix(.36,.52,amber),theta));
		// Late in the day only the low air turns to gold. Overhead stays blue.
		vec3 late=mix(vec3(1.02,.70,.47),vec3(.74,.80,.96),smoothstep(.10,.72,theta+.16*(1.-rim)));
		film*=mix(vec3(.76,.86,.957),late,amber);
		film+=amber*vec3(.287,.103,.052)*exp(-theta*4.);
		// Clouds are lit from the same bearing as the ground below them.
		film=cumulus_over(film,dir,phi,alt,mix(vec3(4.3,4.05,3.70),vec3(4.1,2.62,1.42),amber),
			mix(vec3(.62,.76,.98),vec3(.66,.60,.72),amber));
		vec3 haze_color=mix(air,vec3(1.83,1.33,.77),rim*.89);
		col=mix(film,haze_color,exp(-theta*13.5)*.75);
		col+=vec3(1.,.751,.472)*(.48*exp(-chord*4.)+.82*exp(-chord*18.));
		col+=vec3(10.,7.,4.5)*(1.-smoothstep(.0043,.0062,chord));
		floor_color=mix(vec3(.46,.295,.154),vec3(.222,.130,.087),amber);
	}
	COLOR=mix(floor_color,min(col,vec3(16.)),smoothstep(-.31,-.045,alt));
	if(AT_CUBEMAP_PASS)COLOR=overcast_over(COLOR,alt,mix(vec3(1.),vec3(.86,.70,.60),float(climate==1)));
}
