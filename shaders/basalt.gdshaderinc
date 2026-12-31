// Lava that cooled slowly and shrank into columns. They stand side by side, none as wide as the
// next, and break across at heights of their own. Water darkens them, moss hangs from the ledges.
Hewn columns(vec3 at,vec2 ahead,float over,float under,vec3 survey,float moist,float pixel){
	// The same sixteen ways to face as cut stone.
	float turn=round(atan(ahead.y,ahead.x)*(16./TAU))*(TAU/16.);
	vec3 side=vec3(-sin(turn),0.,cos(turn));
	vec2 wall=vec2(dot(at,side),at.y);
	float broad=bed_noise(wall*.075+turn),patchy=bed_noise(wall*.23+3.*turn),rough=2.*bed_noise(wall*1.3)-1.;
	// Columns lean a little together and swell and shrink on the way up. In places the lava
	// cooled too fast for them and stayed one mass.
	float formed=smoothstep(.30,.62,bed_noise(vec2(wall.x*.05,wall.y*.11)+7.+turn)+.15*(patchy-.5));
	float u=(wall.x+1.1*(broad-.5)+.05*rough)/.62;
	float n=floor(u),left=n+.62*(block_hash(vec2(n,turn),1.)-.5),right=n+1.+.62*(block_hash(vec2(n+1.,turn),1.)-.5);
	if(u<left){right=left;n-=1.;left=n+.62*(block_hash(vec2(n,turn),1.)-.5);}
	else if(u>right){left=right;n+=1.;right=n+1.+.62*(block_hash(vec2(n+1.,turn),1.)-.5);}
	float x=(u-left)/(right-left),wide=.62*(right-left);
	// Each drum is as long as it happened to crack.
	float tall=1.1+1.9*block_hash(vec2(n,turn),2.);
	float drum=wall.y/tall+9.*block_hash(vec2(n,turn),3.)+.05*rough,row=floor(drum),y=fract(drum)*tall;
	float a=block_hash(vec2(n+17.*turn,row),4.),b=block_hash(vec2(n+17.*turn,row),5.);
	vec3 stone=mix(vec3(.050,.050,.052),vec3(.098,.094,.088),smoothstep(.25,.75,patchy+.25*rough))*(.78+.44*a);
	stone=mix(stone,vec3(.112,.074,.046),.45*smoothstep(.55,.8,broad+.3*(patchy-.5)+.1*rough));
	// Two or three sides of a column show. Each is flat and turns away from the next.
	float facet=smoothstep(.27,.33,x)+smoothstep(.67,.73,x)-1.;
	float fine=1.-smoothstep(.07,.28,pixel);
	Hewn cut=Hewn(stone,(side*(.55*facet+.30*(b-.5))+vec3(0.,.22*(a-.5),0.))*mix(.25,1.,formed)*(.3+.7*fine),0.);
	float gap=min(x,1.-x)*wide,crack=1.-smoothstep(.01,.07+pixel,gap),broken_off=1.-smoothstep(.01,.04+pixel,min(y,tall-y));
	float near=.06/(.06+pixel);
	cut.shade=near*mix(.15,1.,formed)*max(.62*crack,.5*broken_off*step(.3,b));
	// What the survey has painted: how wet the rock is and where things grow on it.
	float green=smoothstep(.0,.035,survey.g-max(survey.r,survey.b)),dark=clamp(dot(survey,vec3(.3,.6,.1))/.021,.45,1.25);
	cut.colour*=dark;
	float hang=bed_noise(vec2(wall.x*1.9+.3*rough,wall.y*.33)),ledge=1.-smoothstep(.1,.5+2.6*hang*hang,over+.25*rough);
	float moss=max(ledge*smoothstep(.35,.7,patchy+.5*moist),green*smoothstep(.42,.62,.55*hang+.45*patchy+.12*rough));
	cut.colour=mix(cut.colour,mix(vec3(.036,.048,.014),vec3(.078,.105,.030),.5+.5*rough),.85*moss);
	cut.shade*=1.-.6*moss;
	cut.slope*=1.-.5*moss;
	// Damp and splinters below.
	cut.colour*=1.-.35*(1.-smoothstep(0.,2.,under+.6*rough));
	return cut;
}
