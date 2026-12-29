// The marsh and tidal beach share a water table. Preserve the geometry
// of live tire tracks while replacing dry ripples with clay and wet sand.
#include "res://shaders/surf.gdshaderinc"
uniform float surf_seconds;

struct ShoreSkin {
	vec3 colour;
	vec2 slope;
	float occlusion;
	float roughness;
	float gloss;
};

ShoreSkin shore_skin(vec2 zone,vec3 pos,vec2 dx,vec2 dy,float dist,float cut,float pack,
		float slope,float mineral,float mantle,float coarse,vec3 sand,vec2 grain,float rough){
	vec2 p=pos.xz;
	float fleck=bed_noise(p*.814+vec2(mantle,mineral)*3.3);
	float mottling=bed_noise(p*.136+.38*fleck+mantle);
	float grainy=mix(.5,bed_noise(p*4.71+fleck*1.8),coarse);
	float variegation=.35*(fleck-.5)+.28*(mottling-.5)+.12*(grainy-.5)+.19*(mineral-.5);
	float rock=smoothstep(.045,.74,-zone.x+.24*variegation);
	float grove=smoothstep(.08,.68,zone.x+.63*variegation);
	float h=pos.y+.098*variegation;
	float damp=1.-smoothstep(.17,1.14,h);
	float tide=(1.-smoothstep(25.,135.,zone.y))*damp*(1.-rock)*(1.-grove);
	float glaze=0.;
	if(h<.59 && zone.y<64.){
		float stage=surf_at(p,h-cut,zone.y,surf_seconds).x;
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
		float mud=1.-smoothstep(.12,1.85,h+.67*variegation);
		float green=smoothstep(.32,.73,mottling+.32*(mantle-.5)+.21*(fleck-.5))*(1.-mud);
		float churn=max(pack,smoothstep(.002,.039,abs(cut)));
		green*=1.-churn;
		vec3 peat=mix(vec3(.132,.073,.036),vec3(.095,.104,.042),green);
		peat=mix(peat,vec3(.065,.033,.015),mud);
		peat*=1.+1.24*variegation;
		float a=.0;
		vec2 crag=vec2(0.);
		float relief=1.-smoothstep(41.,110.,dist);
		if(relief>0.){
			// Cross the two scanned layers at different scales and use the
			// high parts of the second layer to break up the first.
			vec2 uv=p*.63+vec2(mottling,fleck)*.059;
			vec2 st=drift_turn*p*.554+.112*vec2(mineral,mottling);
			vec4 clay=textureGrad(relief_map,vec3(uv,CLAY),dx*.63,dy*.63);
			vec4 litter=textureGrad(relief_map,vec3(st,SCREE),drift_turn*dx*.554,drift_turn*dy*.554);
			float shift=.63*mottling+.37*fleck+.24*(litter.b-clay.b);
			float weight=smoothstep(.29,.78,shift)*(.48-.28*mud);
			vec4 albedo=textureGrad(aggregate_map,vec3(uv,CLAY),dx*.63,dy*.63);
			vec4 twig=textureGrad(aggregate_map,vec3(st,SCREE),drift_turn*dx*.554,drift_turn*dy*.554);
			float height=mix(clay.b,litter.b,weight);
			vec3 tint=mix(strata_tint(albedo.rgb,CLAY),strata_tint(twig.rgb,SCREE),weight);
			float pit=1.-mix(clay.a,litter.a,weight);
			a=relief*clamp(.91*pit+.52*(.46-height),-.07,.67);
			peat*=mix(vec3(1.),max(vec3(.24),tint)*(1.-.35*a),relief*(.82-.36*pack));
			crag=mix(clay.rg-.5,transpose(drift_turn)*(litter.rg-.5),weight)*1.39*relief;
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
