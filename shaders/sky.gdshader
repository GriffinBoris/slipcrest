shader_type sky;
uniform sampler2D clouds : source_color, filter_linear_mipmap, repeat_enable;
uniform float bearing = 0.96;
uniform float gain = 1.0;
float hash(float n){return fract(sin(n)*4375.587);}
float noise(float x){
	float i=floor(x);
	return mix(hash(i),hash(i+1.),smoothstep(.0,1.,fract(x)));
}
float hills(float theta,float seed){
	float a=0.;
	float w=1.;
	for(int j=0;j<7;j++){
		a+=abs(noise(theta+seed)-.5)*w;
		theta=theta*2.03+17.1;
		w*=.58;
	}
	return a;
}
void sky(){
	vec3 dir=EYEDIR;
	float phi=atan(dir.x,dir.z);
	float alt=asin(dir.y);
	vec2 uv=vec2(.60+(phi-bearing)/TAU,.5-alt/PI);
	vec3 env=texture(clouds,uv).rgb;
	float glare=exp(-2.7*abs(2.*sin((phi-bearing)*.5)));
	vec3 haze=mix(vec3(.62,.659,.685),vec3(1.10,.82,.52),glare);
	vec3 col=mix(env*vec3(.72,1.09,1.73),haze,1.-smoothstep(-.05,.127,alt));
	for(int j=0;j<3;j++){
		float index=float(j);
		float a=(dir.x*.91+dir.z*.72)*9.+.57;
		float h=hills(a,24.7*index)*.099-.008-index*.026;
		vec3 peak=mix(vec3(.242,.235,.286),vec3(.661,.411,.292),glare);
		float cut=smoothstep(h-.0015,h+.0015,alt);
		float ledge=noise((a+alt*4.)*31.+index*44.)*.55+noise((a-alt*6.)*73.)*.45;
		peak*=.81+.53*ledge;
		col=mix(mix(peak,haze,clamp(.48-.15*index+3.9*max(0.,h-alt),0.,.94)),col,cut);
	}
	col=mix(col,vec3(.65,.396,.175),1.-smoothstep(-.25,-.06,alt));
	COLOR=min(col,vec3(13.))*gain;
}
