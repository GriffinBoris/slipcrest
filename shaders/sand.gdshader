shader_type spatial;
render_mode cull_back, world_vertex_coords;
// The data fields are measured in metres. Albedo, grain and wind relief are
// functions of world coordinates. No ground material is repeated over the mesh.
#include "res://shaders/surface.gdshaderinc"
varying vec3 wp;
varying vec2 local_ground;
varying float groove;
varying float soft_layer;
varying float shadow;
varying vec2 face;
varying float strength;
varying float horizon_blend;
varying float bend_light;
varying float cloud;

// The same exposed stretches and deeper pockets used by the contact model.
float drift_zone(vec2 p) {
	vec2 d=abs(mod(p-vec2(0.,174.)+8192.,16384.)-8192.)-vec2(48.,420.);
	vec2 t=(p+phase)*(TAU/16384.);
	float curl=sin(89.*t.x+42.*t.y);
	float stripe=sin(221.*t.y-78.*t.x+2.37*curl);
	float mound=cos(112.*t.x+61.*t.y+1.8*sin(73.*t.y-29.*t.x));
	float zone=.71*stripe+.42*mound+.16*sin(317.*t.x+115.*t.y+2.4*stripe);
	return (2.*smoothstep(-.84,.84,zone)-1.)*smoothstep(0.,116.,max(d.x,d.y));
}

// Irregular crests form where a stretched triangular noise field folds.
// No periodic carrier. Two wind directions deform and erode each other.
float lobe(vec2 origin, vec2 v){
	float angle=TAU*grain(origin);
	float k=max(.5-dot(v,v),0.);
	k*=k;
	return k*k*dot(vec2(cos(angle),sin(angle)),v);
}
float soft(vec2 p){
	vec2 cell=floor(p+dot(p,vec2(.3660254)));
	vec2 v=p-cell+dot(cell,vec2(.21132487));
	vec2 e=v.x>v.y?vec2(1.,0.):vec2(0.,1.);
	return 70.*(lobe(cell,v)+lobe(cell+e,v-e+.21132487)+lobe(cell+1.,v-.57735027));
}
float relief(vec2 q){
	float reach=noise(q*vec2(.142,.22)+18.);
	float swirl=soft(q*.24);
	float exposed=smoothstep(.21,.73,reach+.27*swirl);
	vec2 bend=q+vec2(.28*swirl,.42*swirl+.12*soft(q*.84));
	float dunes=soft(bend*vec2(.75,3.36));
	float lee=soft(vec2(.863*bend.x-.14*bend.y,.94*bend.x+4.96*bend.y));
	float crest=mix(dunes,lee,.16+.38*reach);
	float pocket=soft(q*vec2(1.8,2.2));
	return (.014*crest+.006*crest*crest)*(.12+.88*exposed)+.0025*pocket;
}

void vertex(){
	vec2 c=MODEL_MATRIX[3].xz;
	float step_size=VERTEX.y;
	vec2 rel=VERTEX.xz-c;
	float edge=max(abs(rel.x),abs(rel.y))/step_size;
	vec2 a=floor(c/step_size)*step_size+rel;
	float big=step_size*2.;
	vec2 b=(floor(c/big)+floor(rel/big+.5))*big;
	vec2 p=mix(a,b,smoothstep(52.,71.,edge));
	groove=offset(p);
	float h=base(p)+groove;
	vec3 layer=geology(p);
	face=layer.yz;
	shadow=climate==5?solar_horizon(p,h-groove):layer.x;
	cloud=shade_at(vec3(p.x,h,p.y));
	// Increase the shading footprint continuously at range. Sampling only
	// on the clipmap steps reveals changes of resolution on long slopes.
	float span=distance(c,p);
	// Blend several four-metre height samples on the slope behind each
	// crest. A two-sample gradient exposes the generator's repose steps.
	float radius=clamp(span*.021,mix(1.74,4.84,smoothstep(9.,58.,span)),54.);
	radius=mix(radius,.94+.004*span,face.x);
	vec2 e=vec2(max(radius,step_size*.53),0.);
	vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);

	soft_layer=.5;
	// Use a wider horizon to separate exposed ridgelines from hollows.
	// The constant world radius avoids rings when the clipmap advances.
	vec2 basin=vec2(17.,0.);
	float hollow=base(p+basin.xy)+base(p-basin.xy)+base(p+basin.yx)+base(p-basin.yx)-4.*(h-groove);
	bend_light=clamp(-hollow/14.,-1.,1.);
	if(span<65.){
		vec2 deposit=sheet(p);
		float zone=mix(drift_zone(p),-1.,playa(p));
		deposit.y=mix(deposit.y,zone>0.?.995:.08,.69*abs(zone));
		float blend=1.-smoothstep(19.,62.,span);
		h+=deposit.x*blend;
		soft_layer=mix(.5,deposit.y,blend);
		vec2 r=vec2(max(.11,step_size*.67),0.);
		slope+=blend*vec2(sheet(p-r.xy).x-sheet(p+r.xy).x,
		                   sheet(p-r.yx).x-sheet(p+r.yx).x)/(2.*r.x);
	}
	// Restrict the finest relief to where vertices can sample it. The normal
	// function continues gradually outward until the projected spacing is tiny.
	strength=(1.-smoothstep(.24,.69,length(slope)))*(1.-.88*playa(p));
	if(step_size<.3){
		h+=relief(wind(p))*strength*(.56+.82*soft_layer)*
		   (1.-smoothstep(.001,.021,abs(groove)))*(1.-smoothstep(3.5,8.,distance(p,c)));
	}
	local_ground=p-c;
	wp=vec3(p.x,h,p.y);
	VERTEX=wp;
	NORMAL=normalize(vec3(slope.x,1.,slope.y));
	TANGENT=normalize(vec3(1.,-slope.x,0.));
	BINORMAL=normalize(cross(NORMAL,TANGENT));
}

void fragment(){
	vec2 p=wp.xz;
	vec2 q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	horizon_blend=smoothstep(36.,75.,dist);
	float footprint=max(length(dFdx(local_ground)),length(dFdy(local_ground)));
	float coarse=1.-smoothstep(.019,.097,footprint);
	float fine=1.-smoothstep(.003,.022,footprint);
	vec2 slope=vec2(0.);
	float cut=groove;
	float compact=0.;
	vec2 floor_state=vec2(0.);
	float lip=0.;
	float weight=coverage(p);
	if(weight>0.){
		vec2 d=vec2(cell_pitch*.74,0.);
		vec4 edge=vec4(offset(p-d.xy),offset(p+d.xy),offset(p-d.yx),offset(p+d.yx));
		slope=(edge.xz-edge.yw)/(2.*d.x);
		cut=offset(p);
		vec3 uvw=patch_uv(p);
		compact=textureLod(density_grid,uvw,0.).r*weight;
		floor_state=textureLod(substrate_grid,uvw,0.).rg*weight;
		lip=clamp((dot(edge,vec4(.25))-cut)*37.,-.68,1.);
	}
	float trench=smoothstep(.002,.051,-cut);
	float bank=smoothstep(.003,.055,cut);
	// Match Sand.profile and Sand.strata. The colour and sheen of a
	// buried floor disappear behind new loose fill even in a deep cut.
	float wet=0.;
	float firm=0.;
	float fill=0.;
	float contact=compact;
	if(weight>0. && (abs(cut)>.0001 || floor_state.x>.0001)){
		vec2 t=(p+phase)*(TAU/16384.);
		float seam=sin(243.*t.x+119.*t.y+1.47*sin(58.*t.y-77.*t.x));
		float basin=cos(51.*t.x-108.*t.y+1.61*seam);
		float cap=.054+.16*soft_layer+.034*seam;
		fill=smoothstep(.012,.079,max(0.,cut+floor_state.r));
		firm=smoothstep(.50*cap,1.53*cap,-cut)*(1.-fill);
		wet=(.16+.78*smoothstep(-.68,.93,basin))*(.06+.94*smoothstep(.72*cap,cap+.30,-cut));
		wet*=(1.-.76*fill)*(1.-playa(p))*smoothstep(.002,.023,-cut);
		contact=max(compact,(1.-fill)*firm*floor_state.g);
	}
	float clean=(1.-smoothstep(.001,.021,abs(cut)))*(1.-compact);
	vec2 bump=slope*.97;
	// Only wide, irregular mineral deposits survive in the far field.
	// Rotate and bend their coordinates independently of the ripples.
	vec2 stone=vec2(.78*q.x+.626*q.y,.78*q.y-.626*q.x);
	float wash=noise(stone*.0021);
	vec2 drift=vec2(wash-.5,noise(q*.0031)-.5);
	float iron=noise(q*.0077+drift*1.7);
	float detail=(1.-smoothstep(32.,150.,dist))*(1.-smoothstep(.10,.77,footprint));
	float streak=0.;
	float band=.5;
	float patch=0.;
	if(detail>0.){
		vec2 local=q+drift*13.;
		band=noise(local*vec2(.046,.137)+wash*11.);
		streak=noise(local*vec2(.157,.376)+band*1.71)-.5;
		float lamina=noise(local*vec2(.051,.41)+vec2(iron*8.,band*1.84))-.5;
		float crest=noise(local*vec2(.41,.083)+band)-.5;
		patch=mix(crest,lamina,strength)*detail;
	}
	// Low-contrast, wind-scoured sand sheets retain detail at distance.
	float mantle=noise((stone+drift*62.)*.018+iron*1.55);
	float mineral=noise(stone*.052+vec2(mantle,iron)*2.36);
	float variation=((mantle-.5)*.18+(mineral-.5)*.11)*(1.-smoothstep(2.,12.,footprint));
	float lightness=clamp(.394+variation+(wash-.5)*.29+(iron-.5)*.178+patch*.102+wp.y*.00129,0.,1.);
	// Warm iron-rich sand sits low, pale quartz is sorted onto the brinks.
	lightness=clamp(lightness+.145*bend_light,0.,1.);
	vec3 sand=mix(vec3(.39,.145,.053),vec3(.94,.57,.262),lightness);
	sand*=1.+min(0.,bend_light)*.11;
	float grain_tint=1.+patch*.113+detail*((band-.5)*.172+streak*.121);
	// Smaller drifts break up the smooth, broad faces as a rider approaches.
	if(footprint<1.9){
		float dunelet=soft(stone*.24+vec2(mineral,mantle)*3.);
		float eddy=soft(vec2(q.x*.67,q.y*.98)+vec2(patch,dunelet)*.42);
		grain_tint+=(.041*dunelet+.028*eddy)*(1.-smoothstep(.08,1.9,footprint));
	}
	// Broken, wind-sorted streaks. The flow curls around small mounds.
	// Fade by the projected pixel footprint to prevent sparkling at range.
	float drift_detail=1.-smoothstep(.073,.54,footprint);
	if(drift_detail>0.){
		float shear=soft(stone*.39+drift);
		vec2 flow=vec2(q.x*.61,q.y*1.22)+vec2(band+.6*mineral,1.6*streak+.56*shear);

		float flake=soft(flow);
		float belt=soft(flow*vec2(1.69,2.17)+.39*flake);
		float exposed=smoothstep(.32,.83,band+.52*patch+.37*shear);
		float mask=drift_detail*exposed*clean*strength;
		grain_tint+=mask*(.057*flake+.043*belt);
		bump+=downwind*mask*(.028*flake+.022*belt);
	}
	float sparkle=0.;
	// Derive the relief normal in world space. At grazing angles
	// screen-space height derivatives produce pairs of visible lines.
	if(coarse>0.){
		float amount=coarse*clean*strength*(.56+.82*soft_layer);
		float delta=.012+.37*footprint;
		float h=relief(q);
		vec2 slope_detail=vec2(relief(q+vec2(delta,0.)),relief(q+vec2(0.,delta)))-h;
		bump-=(across*slope_detail.x+downwind*slope_detail.y)*amount/delta;
		grain_tint+=h*amount*3.12;
		// Small clumps, sub-pebble grains and the occasional sun glint.
		float clump=noise(q*vec2(16.,22.)+streak*2.)-.5;
		float fleck=noise(q*64.)-.5;
		float quartz=noise(q*114.+vec2(3.,7.))-.5;
		vec2 grit=vec2(fleck,quartz);
		// Loose clods keep a granular edge. The pressure map burnishes
		// the bottom of the rut even after wind has softened its profile.
		float loose=clamp(1.-contact*.73+.28*bank-.29*wet+.2*fill,0.,1.28);
		bump+=(coarse*vec2(clump,-clump)*.053+fine*grit*.156)*loose;
		grain_tint+=coarse*clump*.132+fine*(fleck*.185+quartz*.14);
		// Sparse mineral fragments at millimetre scale, fixed to the ground.
		float small=1.-smoothstep(.0018,.009,footprint);
		if(small>0.){
			vec2 sub=q*246.+vec2(fleck,quartz)*1.7;
			float dark=grain(floor(sub));
			vec2 seed=vec2(dark,grain(floor(sub)+191.));
			float dot_mask=1.-smoothstep(.041,.39,length(fract(sub)-.5+.31*(seed-.5)));
			grain_tint+=small*dot_mask*(smoothstep(.69,1.,dark)*.24-smoothstep(.82,1.,1.-dark)*.37);
		}
		sparkle=(1.-wet)*loose*fine*smoothstep(.345,.5,quartz)*smoothstep(.16,.31,fleck);
	}
	// Beds of sandstone share a geologic horizon even across a gap.
	// Use height as the vertical texture axis so near-vertical faces keep
	// their strata right down to the scree, without climbing UV streaks.
	if(face.x>.001){
		vec2 at=p-vec2(12698.,-670.);
		float level=wp.y+.048*at.x-.015*at.y+2.1*mantle+.51*mineral;
		vec2 uv=vec2((at.x+.85*at.y)*.61,level);
		float bed=noise(vec2(.025*uv.x,.147*level));
		float rust=noise(uv*vec2(.12,.54)+.16*bed);
		float shale=noise(uv*vec2(.73,4.1)+.3*rust);
		float streaks=noise(vec2(uv.x*.43,.044*uv.y));
		float seam=smoothstep(.52,.89,rust-.21*streaks+.13*shale);
		float silica=smoothstep(.45,.69,bed+.26*rust);
		float limestone=smoothstep(.70,.94,bed+.087*shale);
		vec3 red=mix(vec3(.192,.058,.032),vec3(.443,.156,.062),silica);
		red=mix(red,vec3(.71,.385,.225),limestone);
		red*=.78+.21*streaks+.22*shale-.27*seam;
		float rock=face.x*(.54+.46*(1.-strength));
		sand=mix(sand,red,rock);
		bump+=rock*vec2(streaks-.5,shale-.5)*.42;
	}
	float salt=playa(p);
	if(salt>0.){
		float gypsum=noise(stone*.73+3.*mineral);
		float crust=noise(stone*3.82+gypsum*3.);
		float brine=smoothstep(.23,.9,gypsum*.5+mantle*.6);
		vec3 pale=mix(vec3(.566,.407,.254),vec3(.88,.764,.565),brine);
		sand=mix(sand,pale*(.93+.14*crust),salt);
	}
	// Almost-vertical bank walls have very little XZ area. Project
	// material in two other planes so these grains are not stretched
	// into stripes by a trench. The optical detail never moves a wheel.
	float disturbed=smoothstep(.004,.058,abs(cut));
	if(disturbed*coarse>.001){
		float amount=disturbed*coarse;
		float wall=smoothstep(.23,1.13,length(slope));
		vec2 s=abs(slope)+.001;
		float pebbles=mix(noise(wp.xy*vec2(38.,29.)),noise(wp.zy*41.),s.x/(s.x+s.y));
		float fragments=noise(q*31.+pebbles*.78);
		float scatter=mix(fragments,pebbles,wall);
		float loose=min(1.,fill+.78*bank+.41*wall);
		float fracture=smoothstep(.44,.82,scatter)*(1.-.44*wet);
		bump+=(vec2(fragments,pebbles)-.5)*amount*(.112+.228*loose);
		grain_tint+=amount*((scatter-.5)*.25+.133*loose*(fracture-.46));
	}
	NORMAL=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
	// Finer loose deposits catch more light. Tire-compacted floors stay
	// darker and smooth while displaced shoulders expose fresh grains.
	float clods=(noise(q*13.)-.5)*coarse;
	float tone=1.+(soft_layer-.5)*.196-.091*trench+bank*(.069+.25*clods);
	// Light passes further into damp grains. A freshly exposed seam reads
	// as dark ochre. The sides of a cut carry thin, broken mineral lenses.
	float exposed=firm*clamp(.46+1.35*length(slope),0.,1.);
	if(exposed>.002 && coarse>0.){
		float layers=noise(vec2(.92*q.x+.35*q.y,(wp.y+mantle*.22)*41.));
		tone+=coarse*exposed*((layers-.5)*.21+.092*clods);
	}
	sand*=mix(vec3(1.),vec3(.704,.531,.397),wet);
	tone*=1.-.137*firm+.046*fill;
	tone*=(1.-.207*contact)*(1.-lip*.245);
	sand=mix(sand,vec3(.396,.187,.078),contact*.14);
	ALBEDO=sand*grain_tint*tone;
	ROUGHNESS=clamp(.87-.036*bank-.204*contact-.27*wet-.31*sparkle,.31,.97);
	SPECULAR=.228+.18*wet;
	AO=(1.-trench*.21-.32*max(0.,lip))*(1.-.67*face.y)*(1.+.22*min(bend_light,0.));
	// Glints are part of the light pass, so they respect light angle,
	// occlusion and headlights. No emissive sparkle on a dark night.
}

void light(){
	// Blend smoothly into the precomputed sun horizon beyond the riders.
	float near_shadow=mix(ATTENUATION,1.,horizon_blend);
	float visibility=ATTENUATION;
	if(LIGHT_IS_DIRECTIONAL){
		visibility=(1.-smoothstep(.022,.59,shadow))*near_shadow*(1.-cloud);
		if(climate==3) visibility=mix(visibility,1.,.56);
	}
	float cosine=max(0.,dot(NORMAL,LIGHT));
	// Loose grains scatter light back toward the source. Packed tracks
	// have a narrower sheen, strongest along a raking headlight.
	float pressure=1.-smoothstep(.56,.842,ROUGHNESS);
	float grazing=smoothstep(.018,.54,cosine);
	float retro=pow(max(0.,dot(LIGHT,VIEW)),6.);
	float edge=pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
	float scatter=1.+(.22*retro+.094*edge)*(1.-.69*pressure);
	vec3 ochre=mix(vec3(1.,.855,.731),vec3(1.),grazing);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ochre*(visibility/PI)*cosine*scatter;
	float spec=pow(max(dot(normalize(VIEW+LIGHT),NORMAL),0.),mix(21.,91.,pressure));
	float flash=smoothstep(.30,.48,1.-ROUGHNESS)*pow(max(dot(reflect(-LIGHT,NORMAL),VIEW),0.),7.);
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*vec3(1.,.925,.73)*.078*flash;
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*((.012+.039*pressure)*spec+.011*edge)*cosine;
}
