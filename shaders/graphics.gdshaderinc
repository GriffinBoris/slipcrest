// Rest-space graphics remain registered to the panels under suspension
// movement. Filter edges by pixel footprint on distant or oblique panels.
uniform int graphics = 0;
vec3 team_ink(vec3 base, vec3 p){
	if(graphics==0)return base;
	float u=p.z*.83+p.y*.43+abs(p.x)*.49;
	float w=clamp(fwidth(u),.001,.03);
	float s=abs(fract(u+.23)-.5);
	float broad=1.-smoothstep(.085-w,.085+w,s);
	float thin=1.-smoothstep(.012-w,.012+w,abs(s-.124));
	vec3 a=vec3(.026,.037,.046);
	vec3 b=vec3(.91,.64,.19);
	if(graphics==2){
		a=vec3(.024,.13,.194);
		b=vec3(.065,.89,.97);
		float stripe=step(.5,fract(u*11.))*step(.5,fract(p.y*14.));
		broad*=.84+.16*stripe;
	}
	if(graphics==3){
		a=vec3(.91,.68,.31);
		b=vec3(.92,.087,.022);
		broad*=.64+.36*smoothstep(.1,.7,fract((u+p.y)*7.));
	}
	if(graphics==4){
		a=vec3(.011,.018,.060);
		b=vec3(.51,.13,.98);
		broad=max(broad,.88*smoothstep(.4,.5,s));
	}
	float coverage=1.-smoothstep(.026,.091,fwidth(u));
	return mix(mix(base,a,broad*.89*coverage),b,thin*.96*coverage);
}
