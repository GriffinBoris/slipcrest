// Rock that was cut in blocks. The joints run level and plumb, each block came away a little
// askew, and where a row of holes split it, one half of every hole still stands in the face.
// Its colours lie in the wall itself: grey stone, patches that iron has stained, and here and
// there a block that broke lately.
struct Hewn {
	vec3 colour;
	vec3 slope;
	float shade;
};
float block_hash(vec2 cell,float salt){return fract(sin(dot(cell,vec2(127.1,311.7))+salt*74.7)*43758.547);}
// The wall looks toward `ahead` and reaches so many metres over and under this place.
Hewn hewn(vec3 at,vec2 ahead,float over,float under,float pixel){
	// Walls are straight. Sixteen ways to face keep the joints from sliding along a curve.
	float turn=round(atan(ahead.y,ahead.x)*(16./TAU))*(TAU/16.);
	vec3 side=vec3(-sin(turn),0.,cos(turn));
	vec2 wall=vec2(dot(at,side),at.y);
	float broad=.5*bed_noise(at.xz*.031)+.5*bed_noise(wall*.075+turn),patchy=bed_noise(wall*.21+3.*turn),rough=2.*bed_noise(wall*1.3)-1.;
	float u=wall.x+.09*rough,v=wall.y+.07*rough+.05*sin(.31*u);
	float course=v/2.35+.42*sin(.9*v+turn)*.5;
	float row=floor(course);
	float wide=1.9+2.9*block_hash(vec2(row,turn),1.);
	float place=u/wide+7.*block_hash(vec2(row,turn),2.);
	vec2 cell=vec2(floor(place)+31.*turn,row);
	vec2 in_block=vec2(fract(place)*wide,fract(course)*2.35);
	vec2 rest=vec2(wide,2.35)-in_block;
	float a=block_hash(cell,3.),b=block_hash(cell,4.),c=block_hash(cell,5.);
	vec3 stone=mix(vec3(.072,.069,.066),vec3(.118,.111,.101),smoothstep(.3,.7,patchy+.2*rough))*(.86+.28*a);
	stone=mix(stone,vec3(.150,.094,.050),.60*smoothstep(.48,.72,broad+.30*(patchy-.5)+.10*rough));
	stone=mix(stone,vec3(.040,.039,.038),.60*smoothstep(.48,.72,1.-broad+.30*(patchy-.5)+.10*rough));
	// Where a corner split off lately the break is pale. It ends inside the block.
	float spall=.6*noise(wall*.75+9.*vec2(a,c))+.4*noise(wall*2.4);
	stone=mix(stone,vec3(.172,.163,.147),.8*smoothstep(.62,.80,b)*smoothstep(.50,.62,spall));
	// Dust lies on the edge above, damp and splinters below.
	stone=mix(stone,vec3(.270,.250,.212),.75*(1.-smoothstep(.15,.7+2.*pixel,over+.35*rough)));
	stone*=1.-.35*(1.-smoothstep(0.,2.6,under+.6*rough));
	// A block leans as it broke.
	Hewn cut=Hewn(stone,side*.34*(b-.5)+vec3(0.,.30*(c-.5),0.),0.);
	// Edges are chipped round, and the joint between them is dark.
	vec2 gap=min(in_block,rest);
	float joint=min(gap.x,gap.y),line=1.-smoothstep(.012,.05+pixel,joint);
	// Many joints never opened. What split without one is a single larger block.
	vec2 beyond=cell+step(rest,in_block);
	float open=gap.x<gap.y?block_hash(vec2(beyond.x,row),6.):block_hash(vec2(floor(u/5.3+3.*beyond.y),beyond.y),7.);
	float near=.05/(.05+pixel)*smoothstep(.38,.75,open+.25*rough);
	cut.shade=.75*line*near;
	float chip=1.-smoothstep(.03,.16+pixel,joint);
	vec3 off=gap.x<gap.y?side*(in_block.x<rest.x?-1.:1.):vec3(0.,in_block.y<rest.y?-1.:1.,0.);
	cut.slope+=.55*chip*near*off;
	// Drill holes, two feet apart, from the top of the block down.
	float holes=step(.42,c)*smoothstep(0.,.1,in_block.y-2.35*max(0.,.75-1.1*a))*(1.-smoothstep(.02,.05,pixel));
	if(holes>0.){
		float d=(fract(wall.x/.58+b)-.5)*.58,r=.042;
		float inside=holes*(1.-smoothstep(r-pixel*.5,r+pixel,abs(d)));
		cut.slope-=inside*side*clamp(d/r,-1.,1.)*1.3;
		cut.shade+=inside*.30;
		cut.colour*=1.+.15*inside;
	}
	return cut;
}
