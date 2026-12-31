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
// How much holds together at a point, about .47 in the middle. Cut off at a limit it
// gives pieces of every size: ragged crumbs, or torn sheets that pull strings.
float crumbs(float x,float y,float level){
	return .60*drawn(x*2.9,y*3.828125,level)+.40*drawn(x*1.1+.2,y*1.359375,level);
}
float shreds(float x,float y,float level){
	float warp=field(vec2(x*.5,y*.25))-.5;
	float sheet=field(vec2(x*.55+.1*warp,y*.546875+.22*warp));
	float ridge=1.-7.*abs(field(vec2(x*.9+.31,y*1.59375+.5*warp))-.5);
	return .55*sheet+.18*clamp(ridge,-.5,1.)+.33*drawn(x*2.2+.2,y*1.796875,level);
}
