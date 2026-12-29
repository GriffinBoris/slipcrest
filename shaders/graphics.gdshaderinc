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
	if(graphics==5){
		// The sweep of the canyon strata stays in panel space even
		// when the machine pitches or the rider leaves the seat.
		float bed=p.y*.87+p.z*.29+abs(p.x)*.17+.070*sin(p.z*4.4+1.5*p.x*p.x);
		float width=clamp(fwidth(bed),.001,.065);
		float h=fract(bed+.19);
		vec3 coat=mix(base,vec3(.006,.037,.046),.79);
		vec3 band=mix(vec3(.014,.32,.29),vec3(.94,.73,.42),smoothstep(.39-width,.39+width,h));
		band=mix(band,vec3(.95,.19,.020),smoothstep(.46-width,.46+width,h));
		band=mix(band,vec3(.31,.040,.018),smoothstep(.57-width,.57+width,h));
		float seam=smoothstep(.21-width,.21+width,h)*(1.-smoothstep(.65-width,.65+width,h));
		float pin=1.-smoothstep(.014-width,.014+width,abs(h-.72));
		return mix(coat,mix(mix(coat,band,seam),vec3(.93,.67,.31),pin),1.-smoothstep(.032,.065,width));
	}
	float coverage=1.-smoothstep(.026,.091,fwidth(u));
	return mix(mix(base,a,broad*.89*coverage),b,thin*.96*coverage);
}
