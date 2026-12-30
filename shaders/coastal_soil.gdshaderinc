// The marsh and tidal beach share a water table. Preserve the geometry
// of live tire tracks while replacing dry ripples with clay and wet sand.
#include "res://shaders/surf.gdshaderinc"
uniform float surf_seconds;
uniform sampler2D canopy : repeat_disable, filter_linear;
uniform vec3 canopy_window;

// The two channels contain root and sky occlusion and the density
// viewed from above. Blend the projected crown into the last detailed
// shadow cascade. A pair of samples spans the alder and taller pine.
vec2 woodland_light(vec2 p, float fade, float mottling){
	vec2 uv=(p-canopy_window.xy)*canopy_window.z;
	float edge=max(abs(uv.x-.5),abs(uv.y-.5));
	if(edge>=.5 || canopy_window.z==0.)return vec2(0.);
	float alpha=1.-smoothstep(.321,.491,edge);
	float sky=textureLod(canopy,uv,0.).r;
	float sunlight=0.;
	if(fade>0.){
		vec2 ray=key_ray.xz*(canopy_window.z/max(.28,key_ray.y));
		float lower=textureLod(canopy,uv+ray*5.7,0.).g;
		float upper=textureLod(canopy,uv+ray*10.2,0.).g;
		sunlight=max(lower,upper)*(.72+.43*mottling)*fade;
	}
	return vec2(sky,sunlight)*alpha;
}
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
vec3 estuary_tint(vec3 value){
	vec3 albedo=clamp(value/.42,vec3(.17),vec3(2.22));
	return mix(albedo,albedo*albedo,.73);
}

// Where the woodland floor is open turf, bare peat or mud. The pixel shader and
// the individual blades and fallen leaves standing on it share this mask.
// X is the grove, Y green cover and Z mud.
// Turf holds the high ground. Drains and the steep face of a bank stay bare.
vec3 grove_floor(vec2 zone,float h,float mottling,float mantle,float fleck,float variegation,vec4 loam){
	// No stray blades out on the open dunes.
	float grove=smoothstep(.08,.68,zone.x+.63*variegation)*smoothstep(.0,.07,zone.x);
	float bare=smoothstep(.30,.62,length(loam.yz));
	float mud=1.-smoothstep(.12,1.85,h+.67*variegation+7.*loam.x);
	float green=smoothstep(.25,.62,mottling+.32*(mantle-.5)+.21*(fleck-.5)+3.4*loam.x)*(1.-mud)*(1.-bare);
	return vec3(grove,green,mud);
}

struct ShoreSkin {
	vec3 colour;
	vec2 slope;
	float occlusion;
	float roughness;
	float gloss;
};

ShoreSkin shore_skin(vec2 zone,vec3 pos,vec2 dx,vec2 dy,float dist,float cut,float pack,
		float slope,float mineral,float mantle,float coarse,vec3 sand,vec2 grain,float rough,vec4 loam){
	vec2 p=pos.xz;
	float fleck=bed_noise(p*.814+vec2(mantle,mineral)*3.3);
	float mottling=bed_noise(p*.136+.38*fleck+mantle);
	float grainy=mix(.5,bed_noise(p*4.71+fleck*1.8),coarse);
	float variegation=.35*(fleck-.5)+.28*(mottling-.5)+.12*(grainy-.5)+.19*(mineral-.5);
	float rock=smoothstep(.045,.74,-zone.x+.24*variegation);
	float h=pos.y+.098*variegation;
	vec3 ground=grove_floor(zone,h,mottling,mantle,fleck,variegation,loam);
	float grove=ground.x;
	float damp=1.-smoothstep(.17,1.14,h);
	float tide=(1.-smoothstep(25.,135.,zone.y))*damp*(1.-rock)*(1.-grove);
	float glaze=0.;
	if(h<.59 && zone.y<64.){
		float stage=surf_at(p,h-cut,sets_at(p,zone.y,reef_exposure(p).y),surf_seconds,0.).level;
		// The previous high run leaves a sheen above the receding swash.
		float margin=h-max(.046,.83*stage)-.085*variegation;
		glaze=(1.-smoothstep(.003,.329,margin))*(1.-smoothstep(16.,68.,zone.y));
		glaze*=1.-smoothstep(.14,.48,slope);
	}
	float polish=clamp(.83*glaze+.27*tide+.39*pack*tide,0.,1.);
	vec3 strand=mix(sand,sand*vec3(.48,.456,.416),tide);
	float gleam=glaze*(.68+.14*grainy);
	ShoreSkin result=ShoreSkin(strand,grain*(1.-.9*polish),0.,mix(rough,.164,polish),gleam);
	if(rock>0.){
		result.roughness=mix(result.roughness,.67-.41*damp,rock);
		result.gloss=max(result.gloss,.51*damp*rock);
	}
	if(grove>0.){
		float mud=ground.z;
		float green=ground.y;
		float churn=max(pack,smoothstep(.002,.039,abs(cut)));
		green*=1.-churn;
		vec3 peat=mix(vec3(.094,.063,.039),vec3(.070,.090,.036),green);
		peat=mix(peat,vec3(.052,.035,.022),mud);
		peat*=1.+1.24*variegation+clamp(4.*loam.x,-.22,.22);
		// Sedge and salal are only drawn near the rider. Keep their colour beyond.
		float beyond=smoothstep(40.,85.,dist)*(1.-smoothstep(.5,.95,mud*(1.-damp*.3)))*smoothstep(.30,.62,mottling+.3*(mantle-.5));
		peat=mix(peat,vec3(.092,.098,.040)*(.8+.4*fleck),.72*beyond);
		float a=.0;
		vec2 crag=vec2(0.);
		float relief=1.-smoothstep(41.,110.,dist);
		if(relief>0.){
			// Two differently oriented scans with a height-sensitive
			// transition. The wet edge exposes finer clay as organic
			// debris is submerged or churned into the rut.
			vec2 uv=p/1.30+vec2(mottling,fleck)*.043;
			vec2 st=drift_turn*p/2.35+.112*vec2(mineral,mottling);
			vec4 clay=textureGrad(estuary_map,vec3(uv,1.),dx/1.30,dy/1.30);
			vec4 litter=textureGrad(estuary_map,vec3(st,3.),drift_turn*dx/2.35,drift_turn*dy/2.35);
			float shift=.48*mottling+.25*fleck+.27*mineral+.43*(litter.b-clay.b);
			float weight=smoothstep(.06,.68,shift-.48*mud-.28*churn);
			vec4 albedo=textureGrad(estuary_map,vec3(uv,0.),dx/1.30,dy/1.30);
			vec4 twig=textureGrad(estuary_map,vec3(st,2.),drift_turn*dx/2.35,drift_turn*dy/2.35);
			float height=mix(clay.b,litter.b,weight);
			vec3 tint=mix(estuary_tint(albedo.rgb),estuary_tint(twig.rgb),weight);
			vec2 micro=mix(clay.rg-.5,transpose(drift_turn)*(litter.rg-.5),weight);
			float pit=1.-mix(clay.a,litter.a,weight);
			if(green>.02){
				vec2 mat_uv=p*.5+.187*vec2(mottling,mineral);
				vec4 moss=textureGrad(estuary_map,vec3(mat_uv,5.),dx*.5,dy*.5);
				vec4 leaf=textureGrad(estuary_map,vec3(mat_uv,4.),dx*.5,dy*.5);
				float mossy=smoothstep(.0,.96,green+.6*(moss.b-height));
				tint=mix(tint,estuary_tint(leaf.rgb),mossy);
				micro=mix(micro,moss.rg-.5,mossy);
				pit=mix(pit,1.-moss.a,mossy);
				height=mix(height,moss.b,mossy);
			}
			a=relief*clamp(.92*pit+.53*(.46-height),-.07,.67);
			peat*=mix(vec3(1.),max(vec3(.19),mix(vec3(dot(tint,vec3(.27,.61,.12))),tint,.68))*(1.-.44*a),relief*(.88-.43*pack));
			crag=micro*1.72*relief;
		}
		float film=1.-smoothstep(-.03,.37,h+.12*variegation-.21*a-.039*churn);
		float ooze=clamp(.45*mud+.56*film+.26*pack*mud+.14*a,0.,1.);
		result.colour=mix(result.colour,peat*(1.-.23*film),grove);
		result.slope=mix(result.slope,crag*(1.-.66*ooze),grove);
		result.occlusion=grove*max(0.,a);
		result.roughness=mix(result.roughness,.875-.704*ooze,grove);
		result.gloss=max(result.gloss,grove*ooze*.93);
	}
	return result;
}
