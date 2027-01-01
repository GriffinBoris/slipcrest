// Every track cut into the ground around one camera. See TrackAtlas.
uniform sampler2DArray cuts : repeat_disable, filter_linear;
uniform sampler2DArray density_grid : repeat_disable, filter_linear;
uniform sampler2D track_layers : repeat_disable, filter_nearest;
uniform ivec4 track_origin;
uniform float patch_count;
uniform sampler2DArray distant_cuts : repeat_disable, filter_linear;
uniform float distant_count;
uniform vec2 patch_center;
uniform float cell_pitch;

// Texture arrays are recycled on the CPU. Only read an explicitly mapped
// world tile. Clamping an invalid layer or wrapping a coordinate would
// project a previous skid down a row of unrelated sand.
float track_layer(ivec2 at,int count,int row){
	if(any(lessThan(at,ivec2(0))) || any(greaterThanEqual(at,ivec2(count))))return -1.;
	return texelFetch(track_layers,at+ivec2(0,row),0).r-1.;
}
vec3 patch_uv(vec2 p){
	vec2 at=p/(cell_pitch*128.);
	float layer=track_layer(ivec2(floor(at))-track_origin.xy,int(patch_count),0);
	return vec3((fract(at)*128.+.5)/129.,layer);
}
float pressure_at(vec2 p){
	vec3 uv=patch_uv(p);
	return uv.z<0.?0.:textureLod(density_grid,uv,0.).r;
}
float coverage(vec2 p){
	// Fade into the coarser layer before the edge of the high resolution window.
	vec2 d=abs(p-patch_center);
	float border=max(d.x,d.y)/(cell_pitch*128.*patch_count);
	return 1.-smoothstep(.357,.451,border);
}
float distant_coverage(vec2 p){
	vec2 d=abs(p-patch_center);
	return 1.-smoothstep(.365,.455,max(d.x,d.y)/(cell_pitch*256.*distant_count));
}
// Whether a tire has been anywhere near. Most ground has never seen one, and a single look at
// the page table saves every other one. See TrackAtlas.Map.
bool touched(vec2 p){
	float weight=coverage(p);
	if(weight>0. && track_layer(ivec2(floor(p/(cell_pitch*128.)))-track_origin.xy,int(patch_count),0)>-1.)return true;
	return weight<1. && distant_coverage(p)>0.
		&& track_layer(ivec2(floor((p-1.5*cell_pitch)/(cell_pitch*256.)))-track_origin.zw,int(distant_count),int(patch_count))>-1.;
}
float offset(vec2 p){
	float weight=coverage(p);
	float near_cut=0.;
	if(weight>0.){
		vec3 uv=patch_uv(p);
		if(uv.z>=0.)near_cut=textureLod(cuts,uv,0.).r;
		if(weight>=1.)return near_cut;
	}
	float outer=distant_coverage(p);
	if(outer<=0.)return 0.;
	// Align to the centre of each 4x4 block of original samples.
	vec2 at=(p-1.5*cell_pitch)/(cell_pitch*256.);
	float layer=track_layer(ivec2(floor(at))-track_origin.zw,int(distant_count),int(patch_count));
	float far_cut=0.;
	if(layer>=0.){
		vec3 uv=vec3((fract(at)*64.+.5)/65.,layer);
		far_cut=textureLod(distant_cuts,uv,0.).r*outer;
	}
	return mix(far_cut,near_cut,weight);
}

// How far tires have ridden down a plant: 1 is flat on the ground, 2 is worn away. Each pass
// digs deeper, so a line that is ridden again and again becomes a path. Most plants stand where
// no tire has been, and a single look at the page table tells.
float ridden_down(vec2 root,float reach){
	if(!touched(root))return 0.;
	float deep=0.;
	for(int i=0;i<5;i++){
		vec2 p=root+(i==0?vec2(0.):reach*vec2(cos(1.5708*float(i)+.6),sin(1.5708*float(i)+.6)));
		deep=max(deep,.06*pressure_at(p)*coverage(p)-offset(p));
	}
	return smoothstep(.004,.030,deep)+smoothstep(.065,.15,deep);
}
// What is left of a plant, as factors across and up.
vec2 flattened(float ridden){return vec2(1.+.25*min(1.,ridden),1.-.90*min(1.,ridden))*(1.-smoothstep(1.,2.,ridden));}
