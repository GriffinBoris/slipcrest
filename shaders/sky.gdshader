shader_type sky;
#include "res://shaders/clouds.gdshaderinc"
uniform sampler2D ranges : repeat_enable, filter_linear_mipmap;
uniform vec3 solar;
uniform vec3 lunar;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform sampler2D afternoon : filter_linear_mipmap, repeat_enable;
uniform sampler2D daylight : filter_linear_mipmap, repeat_enable;
uniform float bearing = .785398;
uniform int climate;
uniform vec3 evening;

// Hash directions in three dimensions so stars never pinch at the pole.
float grain(vec3 p){
	p=fract(p*.1031);
	p+=dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float stars(vec3 dir,float scale){
	vec3 q=dir*scale;
	float n=grain(floor(q));
	vec3 offset=fract(q)-.5;
	return smoothstep(.952,1.,n)*exp(-dot(offset,offset)*154.);
}

// Optical depth from a continuous cloud base. The rolling cap is
// displaced along the view only at higher elevations. A single filtered
// intersection at the horizon avoids a stack of repeated cloud outlines.
vec3 clouds_over(vec3 clear, vec3 eye, vec3 ray, vec3 beam, float gold, float night){
	float haze=smoothstep(.038,.213,ray.y);
	if(haze<=0.)return clear;
	vec2 rise=ray.xz/max(.033,ray.y);
	vec2 lit=beam.xz/max(.17,beam.y);
	float rim=pow(max(0.,dot(ray,beam)),7.);
	float lod=clamp(log2(.23/max(.024,ray.y)),0.,3.);
	vec2 x=eye.xz+(CLOUD_BASE+68.-eye.y)*rise;
	float broad=cloud_water(x,lod);
	float detail=textureLod(cloud_cells,(x-air_mass.xy)*.00127,lod+.25).r;
	float upper=cloud_water(x+ray.xz*(broad-.57)*112.,lod);
	float mass=mix(broad,upper,.54)+.137*(detail-.5);
	float edge=mass-air_mass.z;
	if(edge<=-.15)return clear;
	// Viewed obliquely, the cloud presents a soft side as well as
	// a base. Limit horizontal travel to the width of a single billow.
	float column=0.;
	float contour=0.;
	for(int k=1;k<=4;k++){
		float level=float(k)*.25;
		float sample_mass=cloud_water(x+ray.xz*(level*154.),lod+.66)-air_mass.z;
		float q=smoothstep(-.048,.096,sample_mass-.105*level*level);
		contour=max(contour,q*level);
		column+=q*.25;
	}
	float density=.70*smoothstep(-.044,.106,edge)+.30*column;
	float cap=smoothstep(.015,.218,edge);
	float occluder=cloud_water(x+lit*(32.+73.*cap),lod+.81);
	float scatter=exp(-clamp(occluder-air_mass.z+.048,0.,.35)*9.6*(.34+cap));
	float silver=.67*exp(-abs(edge)*19.)+.33*contour;
	vec3 white=mix(mix(vec3(1.51,1.49,1.47),vec3(1.59,.571,.278),gold),
	               vec3(.062,.088,.167),night);
	vec3 dark=mix(mix(vec3(.285,.342,.445),vec3(.217,.128,.182),gold),
	              vec3(.009,.015,.033),night);
	vec3 colour=mix(dark,white,clamp(scatter*.68+.32*silver+.29*(detail-.45)+.17*contour,0.,1.));
	colour+=white*(.28+.92*rim)*rim*silver;
	return mix(clear,colour,density*haze*.63);
}

// A far mountain profile is a depth and normal field, separate from
// the playable dunes. Fog fills the lower passes and separates the belts.
vec3 skyline(vec3 background, vec3 dir, float phi, float alt, vec3 beam, float gold, float night){
	if(alt>.215 || alt<-.025)return background;
	vec2 uv=vec2(.134+phi/TAU,1.-(alt*1.185+.031)/.287);
	vec4 range_data=textureLod(ranges,uv,.42);
	if(range_data.a<.002)return background;
	vec2 axis=normalize(dir.xz);
	vec2 n=range_data.rg*2.-1.;
	vec2 xz=axis*n.y+vec2(axis.y,-axis.x)*n.x;
	vec3 norm=vec3(xz.x,sqrt(max(.001,1.-dot(n,n))),xz.y);
	float sun=max(0.,dot(norm,beam));
	float depth=range_data.b;
	float haze=.327*depth+.573*exp(-max(0.,alt)*18.);
	float forward=pow(max(0.,dot(beam,dir)),5.);
	vec3 light=mix(vec3(.218,.137,.091),vec3(.23,.073,.036),gold);
	vec3 shadow=mix(vec3(.046,.052,.082),vec3(.072,.041,.055),gold);
	vec3 body=shadow+light*sun*(.63+.37*norm.y);
	body=mix(body,vec3(.006,.01,.021)+vec3(.007,.013,.026)*sun,night);
	vec3 mist=mix(vec3(.302,.321,.362),vec3(.39,.125,.085),gold);
	mist=mix(mist,vec3(.029,.045,.084),night);
	mist+=mix(vec3(.206,.157,.12),vec3(.57,.215,.09),gold)*forward*(1.-night);
	vec3 peaks=mix(body,mist,clamp(haze+.08+.13*forward,0.,1.));
	peaks=mix(peaks,background,.095*depth+.23*forward);
	return mix(background,peaks,range_data.a);
}

// View ray through the approaching wall of lofted dust. Taper the
// billows with height, letting the sun shine through the thinnest curls.
vec3 haboob(vec3 sky, vec3 ray){
	float along=dot(ray.xz,vec2(.357,-.934));
	float distance_to_front=max(0.,dust_front.x)/max(.04,along);
	float lateral=dot(ray.xz,vec2(.934,.357))*clamp(distance_to_front,140.,1600.);
	vec2 uv=vec2(lateral,ray.y*max(155.,distance_to_front))*.0019;
	uv.y-=air_mass.y*.00031;
	float billow=textureLod(cloud_cells,uv,1.).r;
	float curl=textureLod(cloud_cells,uv*2.73+billow*.047,1.).r;
	float grit=textureLod(cloud_cells,uv*8.71+curl*.026,1.).r;
	float density=billow*.58+curl*.32+grit*.10;
	float top=54.+max(0.,density-.17)*235.;
	float cap=1.-smoothstep(top*.56,top*1.06,ray.y*max(130.,distance_to_front));
	float face=smoothstep(.04,.35,along)*(1.-smoothstep(750.,1900.,distance_to_front));
	float dust=mix(cap*face,1.-smoothstep(.08,.82,ray.y)*.5,dust_front.y);
	float glint=pow(max(0.,dot(ray,solar)),4.);
	vec3 sand=mix(vec3(.217,.091,.046),vec3(.81,.417,.167),density);
	sand+=vec3(.55,.28,.117)*glint*(1.-density);
	return mix(sky,sand,clamp(dust*dust_front.z*(.77+.34*density),0.,.985));
}

void sky(){
	vec3 dir=EYEDIR;
	float phi=atan(dir.x,dir.z);
	float alt=asin(clamp(dir.y,-1.,1.));
	vec2 uv=vec2(.60+(phi-bearing)/TAU,.5-alt/PI);
	vec3 env=texture(clouds,uv).rgb;
	vec3 sun_dir=solar;
	float chord=length(dir-sun_dir);
	float glow=exp(-chord*3.2);
	vec3 warm=vec3(1.,.674,.345);
	// Separate the photographic sky from the game's sun. Sample a little
	// higher through the desert haze and blend to one zenith at the pole.
	vec2 sky_uv=vec2(uv.x+.11,.48-.314*max(0.,alt)-.007*smoothstep(.012,.19,alt));
	sky_uv.y=max(.025,sky_uv.y);
	vec3 photo=texture(daylight,sky_uv).rgb;
	float cover=smoothstep(.315,.91,photo.r);
	float elevation=max(0.,dir.y);
	vec3 haze=mix(vec3(.78,.772,.759),warm*2.3,glow);
	vec3 clear=mix(vec3(.046,.224,.53),vec3(.013,.063,.194),smoothstep(.07,.77,elevation));
	vec3 sky_tint=mix(vec3(.095,.313,.809),vec3(.985,1.08,1.17),cover);
	vec3 clouds_rgb=min(vec3(2.4),photo*sky_tint);
	vec3 col=mix(clear,clouds_rgb,.78*(1.-smoothstep(.57,1.15,alt)));
	// Blue high-altitude scatter and a warm, forward-peaked solar halo.
	float mu=clamp(dot(dir,sun_dir),-1.,1.);
	float mie=.096/pow(max(.045,1.5329-1.46*mu),1.46);
	col+=vec3(.046,.081,.147)*(.54+.46*mu*mu)+warm*mie*.36;
	col=mix(col,haze,exp(-max(0.,alt)*13.4));
	col+=warm*(.16*glow+1.21*exp(-chord*18.)+18.*(1.-smoothstep(.004,.0058,chord)));
	vec3 floor_color=vec3(.40,.215,.112);
	if(climate==1 || climate>=4){
		vec3 day=col;
		// Violet upper sky, thin gold-lit cloud edges, pink anti-solar haze.
		vec3 horizon=mix(vec3(.85,.29,.183),vec3(2.91,.926,.165),glow);
		vec3 zenith=mix(vec3(.246,.125,.23),vec3(.047,.082,.235),smoothstep(.12,.86,alt));
		col=mix(horizon,zenith,smoothstep(-.085,.498,alt));
		vec3 dusk=env/(1.+.42*env);
		float veil=smoothstep(.012,.25,alt)*(1.-smoothstep(.52,1.27,alt));
		col+=dusk*vec3(.94,.384,.261)*veil;
		cover*=smoothstep(.036,.21,alt)*(1.-smoothstep(.65,1.2,alt));
		vec3 gold=mix(vec3(1.56,.543,.191),vec3(.31,.157,.18),cover);
		col=mix(col,gold*(1.+glow),.28*cover);
		col+=vec3(1.,.42,.095)*(.92*glow+3.1*exp(-chord*15.));
		col+=vec3(22.,14.,7.)*(1.-smoothstep(.008,.0107,chord));
		if(climate>=4)col=mix(day,col,evening.x);
		floor_color=vec3(.19,.073,.052);
	}
	if(climate==2 || climate>=4){
		vec3 sunset=col;
		chord=length(dir-lunar);
		glow=exp(-chord*3.2);
		col=mix(vec3(.035,.061,.123),vec3(.0025,.004,.017),smoothstep(-.08,.59,alt));
		float dust=exp(-6.*abs(dot(dir,normalize(vec3(.314,.581,-.92)))));
		col+=vec3(.032,.037,.091)*dust*(.3+.7*env.b/(1.+env.b));
		float star=(stars(dir,63.)+stars(dir,158.)*.7)*(.82+2.*dust);
		col+=vec3(.85,.85,1.)*star*smoothstep(.005,.24,alt);
		col+=vec3(.35,.56,1.)*(.073*glow+.236*exp(-chord*27.));
		float moon=1.-smoothstep(.0108,.0126,chord);
		col+=vec3(1.51,1.85,2.3)*moon*(1.-.29*grain(floor(dir*490.)));
		if(climate>=4)col=mix(sunset,col,evening.y);
		floor_color=vec3(.008,.011,.019);
	}else if(climate==3){
		vec3 dust=mix(vec3(.544,.255,.088),vec3(.385,.203,.123),smoothstep(.04,.678,alt));
		col=dust+vec3(1.,.604,.295)*(.76*glow+.53*exp(-chord*17.));
		col+=(env.r/(1.+env.r))*vec3(.21,.123,.071)*smoothstep(.025,.31,alt);
	}
	if(climate!=3){
		float gold=climate>=4?evening.x:(climate==1?1.:0.);
		float night=climate>=4?evening.y:(climate==2?1.:0.);
		vec3 beam=night>.65?lunar:solar;
		col=clouds_over(col,POSITION,dir,beam,gold,night);
		col=skyline(col,dir,phi,alt,beam,gold,night);
		if(dust_front.z>.001)col=haboob(col,dir);
		if(climate>=4)floor_color=mix(mix(vec3(.40,.215,.112),vec3(.19,.073,.052),gold),vec3(.008,.011,.019),night);
	}
	// Align the photographic sky to the exact solar azimuth. Preserve
	// the horizon and map the measured solar elevation to each preset.
	if(climate<=1){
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
