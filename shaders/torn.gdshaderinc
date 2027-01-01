// Soil and water in the air, torn into pieces. Needs cloud_cells from clouds.gdshaderinc.
// The y of every pattern starts again at 64, so only whole waves of that fit.
float field(vec2 p){return texture(cloud_cells,p).r;}
float chance(vec2 p){
	vec3 q=fract(p.xyx*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
// A sheet draws out as it flies, but what is in it keeps its size. So the pattern goes
// over to twice as many waves each time the sheet has grown to twice its length.
float drawn(float x,float y,float level){
	float m=exp2(floor(level));
	return mix(field(vec2(x*m,y)),field(vec2(x*m*2.+.37,y)),smoothstep(.3,.7,fract(level)));
}
