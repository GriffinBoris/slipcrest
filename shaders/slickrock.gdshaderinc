// Dunes that turned to stone. The wind laid them down in wedges a few metres
// thick, each with fine beds at its own slant, and rain has since cut across
// all of them. Needs block_hash() and cliff_layer() from outcrop.gdshaderinc.
struct Slickrock {
	vec3 colour;
	vec3 slope;
	float shade;
};
Slickrock slickrock(vec3 p,vec3 n,vec3 dx,vec3 dy){
	vec4 broad=textureLod(cloud_cells,p.xz*.0071+.31,1.);
	vec4 patches=textureLod(cloud_cells,p.xz*.047,1.);
	float wedge=(p.y+5.*(broad.g-.5)+1.6*(patches.g-.5)+.031*p.x)/2.7;
	float id=floor(wedge);
	float turn=TAU*block_hash(vec2(id,3.));
	float dip=.10+.30*block_hash(vec2(id,8.));
	vec3 rise=vec3(dip*cos(turn),1.,dip*sin(turn));
	float level=dot(p,rise)+.35*(patches.r-.5);
	vec2 step_size=vec2(dot(dx,rise),dot(dy,rise));
	// One line through a noise texture across the beds, bent a little along them.
	vec2 at=vec2(level*.43,id*.37+.021*(p.x-p.z));
	float lamina=textureGrad(cloud_cells,at,vec2(step_size.x*.43,0.),vec2(step_size.y*.43,0.)).r;
	float above=textureGrad(cloud_cells,at+vec2(.0065,0.),vec2(step_size.x*.43,0.),vec2(step_size.y*.43,0.)).r;
	float thick=textureLod(cloud_cells,vec2(level*.052,id*.21+.4),0.).r;
	// On a flat deck a bed is as wide as a street. From afar that reads as a
	// print, so only the broad stains stay.
	float far=smoothstep(.06,.45,max(length(dx),length(dy)));
	lamina=mix(lamina,.5,far);
	above=mix(above,.5,far);
	thick=mix(thick,.30+.40*broad.b,far);
	vec3 colour=mix(vec3(.420,.172,.088),vec3(.590,.300,.165),smoothstep(.30,.66,thick));
	colour=mix(colour,vec3(.700,.455,.290),smoothstep(.53,.74,thick+.55*(broad.r-.5))*.75);
	colour*=.70+.60*lamina;
	// Lichen and manganese darken old faces in blotches and in streaks below them.
	float speck=texture(cloud_cells,p.xz*.31).r;
	float blotch=smoothstep(.57,.72,.62*speck+.38*patches.b);
	float streak=0.;
	if(n.y<.97){
		float side=dot(p.xz,vec2(.83,-.56));
		streak=smoothstep(.50,.70,textureLod(cloud_cells,vec2(side*.115,.0085*p.y+.3),0.).r)*(1.-smoothstep(.80,.97,n.y));
	}
	colour=mix(colour,colour*vec3(.46,.42,.44),.55*blotch+.27*streak);
	float near=1.-smoothstep(.03,.11,max(length(dx),length(dy)));
	vec3 slope=(rise-n*dot(rise,n))*(lamina-above)*5.;
	float shade=0.;
	if(near>0.){
		Outcrop skin=cliff_layer(p,n,dx,dy,broad.r,speck,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
		colour*=mix(1.,dot(skin.tint,vec3(.27,.61,.12)),.8*near);
		slope+=.55*skin.slope*near;
		shade=.8*skin.occlusion*near;
	}
	return Slickrock(colour,slope,shade);
}
