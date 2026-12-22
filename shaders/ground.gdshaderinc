#include "res://shaders/grade.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
// Evaluate at shared mesh vertices. The same world-space falloff scatters
// small fragments in the gravel pass and leaves bare sand under the arch.
uniform vec4 columns[12];
uniform int column_count=0;
float talus(vec2 p,float span){
	if(column_count==0 || span>55.)return 0.;
	float nearest=8.;
	for(int i=0;i<column_count;i++){
		vec4 post=columns[i];
		vec2 delta=p-post.yz;
		float r2=dot(delta,delta);
		if(r2<441.)nearest=min(nearest,sqrt(r2)-post.w);
	}
	if(nearest>7.)return 0.;
	float toe=nearest+2.27*(noise(p*.48)-.5)+.83*(noise(p*1.55)-.5);
	return (1.-smoothstep(-1.,5.38,toe))*(1.-smoothstep(35.,55.,span));
}

struct Bed {
	float layer;
	float cover;
	float pressed;
	float wear;
	float ore;
};

Bed bed_at(vec2 p, float d, float elevation,float debris){
	float mx=basin_track(p);
	float salt=playa(p);
	float pad=yard(p);
	Bed b=Bed(GRAVEL,0.,0.,0.,0.);
	// Rare stony washes where wind has removed the fines from low ground.
	// Use the same exposed gravel clusters as the instanced stones. Leave
	// the dune faces, start strip and the jump park in their original sand.
	float wash=0.;
	if(elevation<16. && abs(p.x)>6. && park_mix(p)<1.){
		float loose=noise((p+phase)*.067)*.52+.48*noise((p+phase)*.287);
		float scoured=smoothstep(.592,.81,loose);
		if(haul_roads)scoured*=smoothstep(15.,22.,abs(basin_lane(p)));
		wash=.85*scoured*(1.-smoothstep(5.,16.,elevation))*(1.-park_mix(p))*smoothstep(6.,16.,abs(p.x));
	}
	if(mx+salt+pad+wash+debris<=0. && d>=6.1)return b;
	float wear=noise(p*.36+41.)-.5;
	float speck=noise(p*1.54)-.5;
	if(salt>0.){
		b.layer=CRUST;
		// Blown-in sand collects on parts of the pan between shell plates.
		b.cover=salt*(1.-.71*smoothstep(.27,.71,wear+.39*speck+.44*noise(p*.126)));
	}else if(mx>0.){
		b.layer=CLAY;
		vec3 line=race_lines(p,basin_lane(p));
		b.pressed=clamp(.53*line.x+.29*line.z+.11*speck+.061*wear,0.,1.);
		b.cover=smoothstep(.0,.94,mx);
	}else{
		b.wear=lane_wear(pad,d);
		float width=3.64+wear*1.32+speck*.72;
		float lane=1.-smoothstep(width-.94,width+1.28,d);
		float tire=1.-smoothstep(.065,.48,abs(d-1.12+wear*.35+speck*.13));
		float stray=1.-smoothstep(.06,.42,abs(d-2.28+wear*.59));
		b.ore=max(debris,1.-smoothstep(49.,82.,distance(p,vec2(338.,370.))));
		b.cover=max(max(wash,debris),max(lane,smoothstep(.01,.81,pad)));
		b.pressed=max(.22*pad,lane*(.18+.69*tire+.29*stray));
	}
	// Break up the boundary alone so a loose edge never reveals a stencil.
	b.cover=clamp(b.cover*(1.+(1.-b.cover)*(.83*wear+.71*speck)),0.,1.);
	return b;
}

BedsUV project_bed(vec2 p,Bed b){
	return bed_projection(p,b.layer,b.ore,b.wear);
}
float bed_mix(BedsUV uv,float h1,float h2){
	// Favour intact high pebbles over mixing two half-visible ones.
	return smoothstep(.075,.925,uv.blend+(h2-h1)*uv.blend*(1.-uv.blend)*1.67);
}
float bed_height(vec2 p,Bed b,float span){
	if(b.cover<.001 || span>=18.5)return 0.;
	BedsUV uv=project_bed(p,b);
	// Keep the geometry low-passed over its own footprint. Sub-centimetre
	// detail is supplied by normals and light occlusion in the pixel shader.
	float rate=max(.010,span*.0091)*2048.;
	float ha=textureLod(relief_map,vec3(uv.a,b.layer),log2(rate/metres(b.layer))).b;
	float hb=textureLod(relief_map,vec3(uv.b,uv.second),log2(rate*.847/metres(uv.second))).b;
	float depth=b.layer==CRUST?.036:(b.layer==CLAY?.032:mix(.037,.046,b.ore));
	float lift=(mix(ha,hb,bed_mix(uv,ha,hb))-.5)*depth*(1.-b.pressed*.55);
	return b.cover*clamp(lift,-.012,.012)*(1.-smoothstep(6.4,18.5,span));
}
