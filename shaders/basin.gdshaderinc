uniform bool haul_roads=false;
float basin_lane(vec2 p){
	vec2 q=p-vec2(149.,-123.);
	return length(vec2(q.x,max(0.,abs(q.y)-80.)))-42.;
}
float basin_track(vec2 p){
	return haul_roads ? 1.-smoothstep(9.5,15.,abs(basin_lane(p))) : 0.;
}
float basin_height(vec2 p,float h){
	vec2 v=p-vec2(149.,-123.);
	float lane=basin_lane(p);
	if(lane>=52.)return h;
	float camber=smoothstep(-5.,13.,lane)*(.32+3.14*smoothstep(59.,93.,abs(v.y)));
	float track=1.-smoothstep(10.5,18.,abs(lane));
	float lip=0.;
	if(v.x>0.){
		lip=2.64*smoothstep(-24.,-10.,v.y)*(1.-smoothstep(2.,21.,v.y));
		lip+=1.57*smoothstep(24.,34.,v.y)*(1.-smoothstep(37.,51.,v.y));
	}else{
		float bump=.5+.5*cos((v.y-53.)*(TAU/10.5));
		lip=.42*bump*smoothstep(-16.,-4.,v.y)*(1.-smoothstep(49.,60.,v.y));
		lip+=1.82*smoothstep(-67.,-50.,v.y)*(1.-smoothstep(-41.,-24.,v.y));
	}
	float floor_y=15.4+v.y*.013+v.x*.008;
	return mix(floor_y+track*(lip+camber),h,smoothstep(13.,52.,lane));
}
