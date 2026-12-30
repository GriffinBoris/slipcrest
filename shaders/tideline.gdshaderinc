// Rock at the edge of the sea. Swell keeps the lowest part wet and dark, weed
// grows to about the height of a high tide, and barnacles and salt whiten the
// stone above it. X is wet, Y weed and Z the pale crust.
vec3 tideline(vec3 p,vec3 n,float mass,float grit){
	float along=texture(cloud_cells,vec2(p.x*.83-p.z*.56,p.y*.7+.4)*.071).r;
	float high=p.y+1.5*(along-.5)+.55*(grit-.5)+.5*(mass-.5);
	float wet=1.-smoothstep(.55,1.45,high);
	float weed=(1.-smoothstep(.50,.98,high))*smoothstep(.36,.60,grit+.35*along-.10*n.y);
	float crust=smoothstep(.62,1.02,high)*(1.-smoothstep(1.25,2.25,high))*smoothstep(.44,.66,.55*grit+.5*along);
	return vec3(wet,weed,crust);
}
vec3 tide_stain(vec3 stone,vec3 tide,float grit){
	stone=mix(stone,stone*vec3(1.35,1.34,1.28)+vec3(.060,.060,.055),tide.z*(.45+.5*grit));
	stone*=mix(vec3(1.),vec3(.36,.41,.40),tide.x);
	return mix(stone,mix(vec3(.020,.028,.010),vec3(.066,.060,.020),grit),.80*tide.y);
}
