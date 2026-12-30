shader_type sky;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/skyline.gdshaderinc"
#include "res://shaders/cumulus.gdshaderinc"
uniform vec3 lunar;
uniform vec3 evening;

// Hash directions in three dimensions so stars never pinch at the pole.
float grain(vec3 p){
	p=fract(p*.1031);
	p+=dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
// Dark lanes and bright knots along the galactic band.
float grain_cloud(vec3 dir){
	vec2 band=vec2(dot(dir,normalize(vec3(.92,0.,.314))),dot(dir,vec3(.314,.581,-.92)));
	return smoothstep(.30,.72,textureLod(cloud_cells,band*vec2(.31,.42)+.2,0.).r*.6+textureLod(cloud_cells,band*vec2(1.3,1.7),0.).r*.4);
}
float stars(vec3 dir,float scale){
	vec3 q=dir*scale;
	float n=grain(floor(q));
	vec3 offset=fract(q)-.5;
	return smoothstep(.952,1.,n)*exp(-dot(offset,offset)*154.);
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
	vec3 sun_dir=solar;
	float chord=length(dir-sun_dir);
	float glow=exp(-chord*3.2);
	float mu=clamp(dot(dir,sun_dir),-1.,1.);
	float theta=max(0.,alt);
	// Clear desert air: pale and thick along the ground, deep overhead, with
	// the haze brightest where it is looking back towards the sun.
	vec3 col=mix(vec3(.196,.402,.700),vec3(.052,.142,.335),smoothstep(.03,.92,theta));
	col=mix(col,vec3(.655,.800,1.020),exp(-theta*6.8)*.88);
	col*=.90+.20*mu*mu;
	float mie=.096/pow(max(.045,1.5329-1.46*mu),1.46);
	col+=vec3(1.,.82,.60)*(mie*.30+.13*glow+1.21*exp(-chord*18.));
	col+=vec3(18.,13.,8.)*(1.-smoothstep(.0045,.0062,chord));
	vec3 floor_color=vec3(.40,.215,.112);
	if(climate>=4){
		// Low sun: gold along the sunward ground, a rose belt opposite it,
		// and a clean blue zenith above both.
		vec3 day=col;
		float sunward=.5+.5*mu;
		vec3 horizon=mix(vec3(.63,.365,.340),vec3(1.72,.76,.255),pow(sunward,2.6));
		vec3 middle=mix(vec3(.292,.262,.392),vec3(.86,.50,.318),pow(sunward,3.4));
		vec3 zenith=vec3(.066,.112,.262);
		col=mix(middle,zenith,smoothstep(.10,.88,theta));
		col=mix(col,horizon,exp(-theta*7.2));
		col+=vec3(1.,.47,.13)*(.62*glow+2.4*exp(-chord*15.));
		col+=vec3(22.,14.,7.)*(1.-smoothstep(.0075,.0102,chord));
		col=mix(day,col,evening.x);
		floor_color=vec3(.19,.073,.052);
	}
	if(climate==2 || climate>=4){
		vec3 sunset=col;
		chord=length(dir-lunar);
		glow=exp(-chord*3.2);
		col=mix(vec3(.035,.061,.123),vec3(.0025,.004,.017),smoothstep(-.08,.59,alt));
		float mottle=grain_cloud(dir);
		float dust=exp(-6.*abs(dot(dir,normalize(vec3(.314,.581,-.92)))));
		col+=vec3(.032,.037,.091)*dust*(.3+.7*mottle);
		float star=(stars(dir,63.)+stars(dir,158.)*.7)*(.82+2.*dust);
		col+=vec3(.85,.85,1.)*star*smoothstep(.005,.24,alt);
		col+=vec3(.35,.56,1.)*(.073*glow+.236*exp(-chord*27.));
		float moon=1.-smoothstep(.0108,.0126,chord);
		col+=vec3(1.51,1.85,2.3)*moon*(1.-.29*grain(floor(dir*490.)));
		if(climate>=4)col=mix(sunset,col,evening.y);
		floor_color=vec3(.008,.011,.019);
	}
	float gold=climate>=4?evening.x:0.;
	float night=climate>=4?evening.y:1.;
	vec3 beam=night>.65?lunar:solar;
	vec3 sunlight=mix(vec3(4.3,4.05,3.70),vec3(4.2,2.05,.84),gold)*(1.-night);
	vec3 skylight=mix(mix(vec3(.62,.76,.98),vec3(.52,.34,.40),gold),vec3(.026,.038,.070),night);
	// The moon lights the vapour around it.
	skylight+=night*vec3(.10,.13,.20)*(exp(-6.*length(dir-lunar))+.20);
	col=cumulus_over(col,dir,phi,alt,sunlight,skylight);
	col=skyline(col,dir,phi,alt,beam,gold,night);
	if(dust_front.z>.001)col=haboob(col,dir);
	if(climate>=4)floor_color=mix(mix(vec3(.40,.215,.112),vec3(.19,.073,.052),gold),vec3(.008,.011,.019),night);
	// Mirrors and lacquer need a real horizon. The desert floor meets the sky
	// within a couple of degrees in the reflection map, brightest far away.
	float seam=smoothstep(-.31,-.045,alt);
	if(AT_CUBEMAP_PASS){
		seam=smoothstep(-.052,-.012,alt);
		floor_color*=mix(.78,1.34,exp(4.6*min(0.,alt)));
	}
	COLOR=mix(floor_color,min(col,vec3(16.)),seam);
}
