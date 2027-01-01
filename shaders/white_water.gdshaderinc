// Water that air has beaten white: clusters of drops, and drops that fall alone. Tires,
// geysers and falls share it. Needs cloud_cells and key_ray from clouds.gdshaderinc and the
// patterns of torn.gdshaderinc. How it flies is up to the shader that includes this.

// One layer of the drops of a cluster: how much one covers this point, and its tone. Each
// stays within its own cell, so while the cells are small they touch. No row of cells lines
// up with the next. A drop wider than a few pixels is clear inside and bright at its rim.
vec2 drops(vec2 p,vec2 cell,float wide,float dense,float pixel,float salt){
	vec2 g=p/cell;
	g.x+=chance(vec2(floor(g.y),salt));
	vec2 id=floor(g);
	float c=chance(id+salt),lot=fract(c*131.),d=fract(c*57.);
	wide*=.3+d*d*d;
	float drawn_wide=max(min(wide,.49*cell.y),.7*pixel),slack=max(0.,.5-drawn_wide/cell.y);
	vec2 off=(fract(g)-.5-(vec2(lot,fract(c*311.))*2.-1.)*slack)*cell.y;
	float r=length(off)/drawn_wide,edge=.5*pixel/drawn_wide,lens=smoothstep(2.5,6.,drawn_wide/pixel);
	float cover=smoothstep(1.+edge,1.-edge,r)*min(1.,1.5*wide*wide/(drawn_wide*drawn_wide))*step(c,dense);
	return vec2(cover*mix(1.,.55+.45*r*r,lens),lot-.5+lens*(.6*r*r-.5+step(length(off-vec2(.3,-.35)*drawn_wide),.25*drawn_wide)));
}

// Puts a colour with this cover on top of what is there.
vec4 over(vec4 under,vec3 c,float a){
	float all=a+under.a*(1.-a);
	return vec4((c*a+under.rgb*(under.a*(1.-a)))/max(all,1e-4),all);
}

// A cluster at a point of its card. `corner` runs from its middle to 1 and `flow` is the
// same in metres. `cells` is the room of one drop along the flight and across it, and a
// chance, `wide` half the width of a drop. `pattern` is the place in the whole throw, so no
// card shows on its own. `mass` is how much water the eye looks through, `age` how long it
// has flown, whole at .03 and torn at .18, and `sun` how much light reaches it. Returns
// its colour and cover, and how dense the drops are.
vec4 cluster(vec2 corner,vec2 flow,vec3 cells,float wide,vec2 pattern,float mass,float age,float sun,vec3 shade,vec3 snow,float pixel,out float dense){
	float rim=dot(corner,corner),old=smoothstep(.03,.18,age);
	// What has flown for a while is torn on every side.
	vec2 shape=corner*.21+cells.z*vec2(.37,.61);
	float ragged=field(shape)*.62+field(shape*2.7)*.38;
	rim=max(rim+2.6*old*(.50-ragged),smoothstep(.55,1.,rim)*old);
	// The whole throw has thick and thin places. Where it is thin no drops fly.
	float large=field(pattern*vec2(.8,1.)),lump=field(pattern*vec2(2.4,2.9)+.37);
	dense=min(1.,mass*1.5*smoothstep(.34,.60,.5*large+.5*lump+.22*(mass-.7)+.25*smoothstep(.25,.0,age)))*clamp(1.3-1.3*rim-1.4*(.55-lump),0.,1.);
	// Most drops are small and only a few are large.
	vec2 fine=drops(flow-.21*cells.xy,cells.xy*.55,.45*wide,dense,pixel,cells.z+83.);
	vec2 one=drops(flow,cells.xy,.80*wide,dense*.9,pixel,cells.z),two=drops(flow+.37*cells.xy,cells.xy*2.3,1.5*wide,dense*.45,pixel,cells.z+41.);
	float tone=two.x>.5 ? two.y : one.x>.5 ? one.y : .6*fine.y,bare=(1.-one.x)*(1.-two.x)*(1.-.8*fine.x);
	sun=clamp(sun+.45*tone+.8*(lump-.5)+.3*(large-.5),0.,1.);
	// While it is young the drops still stand so close that they hide what is behind them.
	// Later the finest hang between the others as mist.
	float packed=max(.94*smoothstep(.55,.95,dense)*smoothstep(.62,.18,age),.26*dense*smoothstep(1.3,.3,age));
	sun-=.30*bare;
	return vec4(snow*mix(shade,vec3(1.),max(sun,0.)),1.-bare*(1.-packed));
}

// A single drop at a point `corner` of its card, `flow` from its middle in its own widths.
// `wide` is its width in pixels. Close up it is a lens: the sky stands at its foot, and the
// rim is dark.
vec4 single(vec2 corner,vec2 flow,float wide,vec3 ray,vec3 deep,vec3 foam,out float shine){
	float r=length(corner),lens=smoothstep(1.5,4.,wide),sky=smoothstep(.35,-.45,flow.y);
	shine=smoothstep(.45,.15,distance(flow,ray.xy*.5));
	vec4 look=over(vec4(deep,0.),mix(foam,mix(deep,foam,sky),lens),mix(1.,.30+.55*sky+.4*smoothstep(.6,.95,r),lens));
	look=over(look,foam,shine);
	look.a*=min(1.,2.5*(1.-r));
	return look;
}

// Drops send most of the light on almost straight ahead, so white water is brightest against
// the sun. BACKLIGHT holds how much gets through and how much shines.
void light(){
	float ahead=max(0.,dot(-VIEW,LIGHT)),facing=.60+.40*dot(NORMAL,LIGHT);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*((facing+BACKLIGHT.r*(1.5*pow(ahead,6.)+3.*pow(ahead,40.)))/PI);
	if(LIGHT_IS_DIRECTIONAL) SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*BACKLIGHT.g*1.5;
}
