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
		vec3 env=texture(clouds,uv).rgb;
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
		film*=mix(vec3(.76,.86,.957),vec3(.92,.646,.48),amber);
		film+=amber*vec3(.287,.103,.052)*exp(-theta*4.);
		// High, thin cloud in a second layer. Keep the sun direction from
		// the direct light. Only the high-frequency mottling comes from
		// the second plate, so there is no duplicated solar disc.
		vec2 cloud_uv=vec2(uv.x+.093,.486-.204*theta);
		vec3 high_cloud=min(vec3(1.85),textureLod(daylight,cloud_uv,1.).rgb);
		float cloud_light=smoothstep(.31,.93,high_cloud.r)*smoothstep(.041,.23,theta);
		film=mix(film,high_cloud*mix(vec3(1.,.971,.938),vec3(1.111,.661,.378),amber),.418*cloud_light);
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
