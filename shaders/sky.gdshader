shader_type sky;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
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

void sky(){
	vec3 dir=EYEDIR;
	float phi=atan(dir.x,dir.z);
	float alt=asin(clamp(dir.y,-1.,1.));
	vec2 uv=vec2(.60+(phi-bearing)/TAU,.5-alt/PI);
	vec3 env=texture(clouds,uv).rgb;
	vec3 sun_dir=normalize(vec3(1.,climate==4?evening.z:(climate==1?.162:.608),1.));
	float chord=length(dir-sun_dir);
	float glow=exp(-chord*3.2);
	vec3 warm=vec3(1.,.674,.345);
	// Separate the photographic sky from the game's sun. Sample a little
	// higher through the desert haze and blend to one zenith at the pole.
	vec2 sky_uv=vec2(uv.x+.11,.485-.32*max(0.,alt)-.017*smoothstep(.012,.19,alt));
	sky_uv.y=max(.025,sky_uv.y);
	vec3 photo=texture(daylight,sky_uv).rgb;
	float cover=smoothstep(.315,.91,photo.r);
	float elevation=max(0.,dir.y);
	vec3 haze=mix(vec3(.986,.864,.731),warm*2.3,glow);
	vec3 clear=mix(vec3(.105,.315,.632),vec3(.028,.104,.283),smoothstep(.07,.77,elevation));
	vec3 sky_tint=mix(vec3(.269,.756,1.37),vec3(1.14,1.16,1.22),cover);
	vec3 clouds_rgb=min(vec3(1.41),photo*sky_tint);
	vec3 col=mix(clear,clouds_rgb,.88*(1.-smoothstep(.57,1.15,alt)));
	col=mix(col,haze,exp(-max(0.,alt)*13.5));
	col+=warm*(.16*glow+1.21*exp(-chord*18.)+18.*(1.-smoothstep(.004,.0058,chord)));
	vec3 floor_color=vec3(.40,.215,.112);
	if(climate==1 || climate==4){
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
		col=mix(col,gold*(1.+glow),.75*cover);
		col+=vec3(1.,.42,.095)*(.92*glow+3.1*exp(-chord*15.));
		col+=vec3(22.,14.,7.)*(1.-smoothstep(.008,.0107,chord));
		if(climate==4)col=mix(day,col,evening.x);
		floor_color=vec3(.19,.073,.052);
	}
	if(climate==2 || climate==4){
		vec3 sunset=col;
		chord=length(dir-normalize(vec3(1.,.608,1.)));
		glow=exp(-chord*3.2);
		col=mix(vec3(.035,.061,.123),vec3(.0025,.004,.017),smoothstep(-.08,.59,alt));
		float dust=exp(-6.*abs(dot(dir,normalize(vec3(.314,.581,-.92)))));
		col+=vec3(.032,.037,.091)*dust*(.3+.7*env.b/(1.+env.b));
		float star=(stars(dir,63.)+stars(dir,158.)*.7)*(.82+2.*dust);
		col+=vec3(.85,.85,1.)*star*smoothstep(.005,.24,alt);
		col+=vec3(.35,.56,1.)*(.073*glow+.236*exp(-chord*27.));
		float moon=1.-smoothstep(.0108,.0126,chord);
		col+=vec3(1.51,1.85,2.3)*moon*(1.-.29*grain(floor(dir*490.)));
		if(climate==4)col=mix(sunset,col,evening.y);
		floor_color=vec3(.008,.011,.019);
	}else if(climate==3){
		vec3 dust=mix(vec3(.544,.255,.088),vec3(.385,.203,.123),smoothstep(.04,.678,alt));
		col=dust+vec3(1.,.604,.295)*(.76*glow+.53*exp(-chord*17.));
		col+=(env.r/(1.+env.r))*vec3(.21,.123,.071)*smoothstep(.025,.31,alt);
	}
	COLOR=mix(floor_color,min(col,vec3(16.)),smoothstep(-.31,-.045,alt));
}
