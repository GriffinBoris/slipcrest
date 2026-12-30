#include "res://shaders/grade.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
// Evaluate at shared mesh vertices. The same world-space falloff scatters
// small fragments in the gravel pass and leaves bare sand under the arch.
uniform vec4 columns[24];
uniform int column_count=0;
// Metres to the nearest foot of a sea cliff, up to five. See tools/cliff_foot.py.
uniform sampler2D cliff_foot : repeat_disable, filter_linear, hint_default_black;
float cliff_distance(vec2 p){
	if(p.y< -2778. || p.y> -2270. || abs(p.x-(p.x<0.?-576.:692.))>190.)return 5.;
	vec2 at=p-vec2(p.x<0.?-768.:500.-384.,-2780.);
	return 5.-5.*textureLod(cliff_foot,at/vec2(768.,512.),0.).r;
}
// Rubble around standing rock. Also returns the clearance to the closest rock,
// so the bank below is only worked out where there is one.
float talus(vec2 p,float span,out float gap){
	gap=9.;
	if(span>62.)return 0.;
	float cliff=cliff_distance(p);
	gap=cliff<4.?0.:9.;
	float nearest=1.1+1.35*cliff;
	for(int i=0;i<column_count;i++){
		vec4 post=columns[i];
		vec2 delta=p-post.yz;
		float r2=dot(delta,delta);
		// A boulder sheds far less rubble than a pillar does.
		if(r2<256.){
			float clear=sqrt(r2)-post.w;
			gap=min(gap,clear);
			nearest=min(nearest,clear*mix(4.6,1.,smoothstep(1.8,3.6,post.w)));
		}
	}
	if(nearest>7. || span>55.)return 0.;
	float toe=nearest+2.27*(noise(p*.48)-.5)+.83*(noise(p*1.55)-.5);
	return (1.-smoothstep(-1.,5.38,toe))*(1.-smoothstep(35.,55.,span));
}

// Wind banks sand against the foot of standing rock, steepest at the rock and
// tallest on the sheltered side. Only the drawn ground carries it. The bank is
// narrower than the clearance a machine keeps from the stone.
float footing_bank(vec2 p,float span){
	float high=0.;
	float cliff=cliff_distance(p);
	if(cliff<4.){
		float ragged=1.3*(noise(p*.41)-.5)+.5*(noise(p*1.7)-.5);
		float t=clamp(1.-(cliff-.3+ragged)/(1.4+1.5*noise(p*.13+7.)),0.,1.);
		high=t*t*(.34+.46*noise(p*.13+7.));
	}
	for(int i=0;i<column_count;i++){
		vec4 post=columns[i];
		vec2 delta=p-post.yz;
		float size=smoothstep(.4,4.,post.w);
		float wide=mix(.62,2.3,size);
		float limit=post.w+wide+.5;
		float r2=dot(delta,delta);
		if(r2>limit*limit)continue;
		float d=sqrt(r2);
		vec2 out_dir=delta/max(d,.01);
		float lee=.5+.5*dot(out_dir,vec2(-.357,.934));
		float ragged=(noise(p*.83+post.yz)-.5)*mix(.30,1.1,size)+.22*(noise(p*2.9)-.5);
		float t=clamp(1.-(d-post.w+.2+ragged)/(wide*(.62+.55*lee)),0.,1.);
		high=max(high,t*t*mix(.17,.52,size)*(.60+.62*lee));
	}
	return high*(1.-smoothstep(44.,62.,span));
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
