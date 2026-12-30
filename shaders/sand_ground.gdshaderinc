// The ground under every rider. WOODLAND adds the loam bed and standing water.
// Dunes compile without them, which keeps the desert a millisecond cheaper.
// The bed, scan samples and wind relief use world metres. Only the sand
// simulation writes the deformation, compaction and substrate channels.
uniform sampler2D mineral_relief : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D mineral_grains : repeat_enable, filter_linear_mipmap_anisotropic;
#include "res://shaders/surface.gdshaderinc"
uniform sampler2D silt_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D silt_n : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D silt_h : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_n : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_h : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float ring_scale=1.;
uniform bool flooded=true;
uniform bool economy=false;
uniform bool balanced=false;
uniform sampler2D sand_table : repeat_enable, filter_linear;

// Integer sites match grain() around the origin. Filtering the four values
// in hardware replaces four rounds of integer hashing per noise sample.
// Keep the world-sized hashes for unbounded high-frequency grain and chips.
vec4 site_data(vec2 site){
	return texelFetch(sand_table,(ivec2(site)+ivec2(512))&ivec2(1023),0);
}
float bed_noise(vec2 p){
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return textureLod(sand_table,(floor(p)+f+512.5)/1024.,0.).r;
}
uniform float pixel_filter=1.;
#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/aggregate.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/coastal_soil.gdshaderinc"
#include "res://shaders/shore_sand.gdshaderinc"

varying vec3 wp;
varying vec2 local_ground;
varying float groove;
varying float soft_layer;
varying float shadow;
varying vec2 face;
varying float trail;
varying float strength;
varying float horizon_blend;
varying float branch_shadow;
varying float bend_light;
varying float cloud;
varying float debris;
varying vec3 grain_normal;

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
	vec2 gradient=site_data(origin).gb*2.-1.;
	float k=max(.5-dot(v,v),0.);
	k*=k;
	return k*k*dot(gradient,v);
}
float soft(vec2 p){
	vec2 cell=floor(p+dot(p,vec2(.3660254)));
	vec2 v=p-cell+dot(cell,vec2(.21132487));
	vec2 e=v.x>v.y?vec2(1.,0.):vec2(0.,1.);
	return 70.*(lobe(cell,v)+lobe(cell+e,v-e+.21132487)+lobe(cell+1.,v-.57735027));
}
#include "res://shaders/sand_patches.gdshaderinc"
#include "res://shaders/aeolian.gdshaderinc"

// Triangular stochastic tiling in wind space. Neighbours share the
// same sample of the scan at each corner, including across diagonal
// boundaries. Compensate for lost contrast where three sites crossfade.
vec3 minerals(vec2 uv, vec2 dx, vec2 dy){
	vec2 lattice=vec2(uv.x-uv.y*.57735027,uv.y*1.15470054)*1.84;
	vec2 a=floor(lattice);
	vec2 t=fract(lattice);
	if(t.x+t.y>1.){a+=1.; t-=1.;}
	vec2 sign_step=vec2(t.x+t.y<0.?-1.:1.,0.);
	vec2 b=a+sign_step;
	vec2 c=a+sign_step.yx;
	t=abs(t);
	vec3 w=vec3(max(0.,1.-t.x-t.y),t);
	w=w*w*(3.-2.*w);
	w*=inversesqrt(max(.0001,dot(w,w)));
	vec2 u=uv+site_data(a).ra;
	vec2 v=uv+site_data(b).ra;
	vec2 r=uv+site_data(c).ra;
	vec3 average=vec3(.502,.498,.3725);
	vec3 p=vec3(textureGrad(mineral_relief,u,dx,dy).rg,textureGrad(mineral_grains,u,dx,dy).g)-average;
	vec3 q=vec3(textureGrad(mineral_relief,v,dx,dy).rg,textureGrad(mineral_grains,v,dx,dy).g)-average;
	vec3 s=vec3(textureGrad(mineral_relief,r,dx,dy).rg,textureGrad(mineral_grains,r,dx,dy).g)-average;
	return p*w.x+q*w.y+s*w.z;
}

// Small, angular breaks above the conserved surface. Keep this
// sub-centimetre roughness out of the wheel solver and the volume map.
float broken_bank(vec2 p, float delta){
	float rim=smoothstep(.001,.027,delta);
	if(rim==0.)return 0.;
	vec2 at=p*12.6;
	float chip=noise(at+noise(at*.41)*1.54);
	float crumb=noise(p*24.1+chip*.54);
	float block=noise(p*5.41+vec2(chip,crumb)*.54);
	float islands=smoothstep(.26,.79,block+.23*(crumb-.5));
	return ((islands-.46)*.019+(smoothstep(.28,.71,chip)-.50)*.022+(crumb-.50)*.011)*rim;
}

// Projection of the perspective frustum onto the XZ plane, expressed
// as a conservative wedge. No terrain height is assumed. For a camera
// looking almost straight up or down the wedge can cover everything.
bool outside_view(vec2 rel,float margin,mat4 cam,mat4 proj){
	if(proj[3][3]!=0.)return false;
	vec2 center=-cam[2].xz;
	vec2 extent_x=cam[0].xz/proj[0][0];
	vec2 extent_y=cam[1].xz/proj[1][1];
	// Off-axis projections may put the eye outside a centred wedge.
	// Expand both screen half-axes to enclose the shifted rectangle.
	extent_x*=1.+abs(proj[2][0]);
	extent_y*=1.+abs(proj[2][1]);
	float sq=dot(center,center);
	if(sq<.00001)return false;
	vec2 along=center*inversesqrt(sq);
	vec2 axis=vec2(-along.y,along.x);
	float reach=dot(center,along)-abs(dot(extent_x,along))-abs(dot(extent_y,along));
	if(reach<=.0001)return false;
	float width=abs(dot(extent_x,axis))+abs(dot(extent_y,axis));
	float depth=dot(rel,along);
	float side=abs(dot(rel,axis));
	return side*reach-depth*width>margin*length(vec2(reach,width));
}

void vertex(){
	vec2 c=MODEL_MATRIX[3].xz;
	// The depth mesh skips every other vertex. Anchor it to its own
	// lattice so its triangles cannot alternate across the visible sand.
	float step_size=abs(VERTEX.y);
	bool caster=VERTEX.y<0.;
	float pitch=caster?2.*step_size:step_size;
	vec2 a=(floor(c/pitch)+round((VERTEX.xz-c)/pitch))*pitch;
	vec2 rel=a-c;
	float scale_ring=step_size>=64.*cell_pitch ? max(.75,ring_scale) : ring_scale;
	float edge=max(abs(rel.x),abs(rel.y))/(step_size*scale_ring);
	// Each outer strip morphs to its neighbour after the inner seam.
	// Match the 192 / 224 / 224 / 192 / 144 widths in Field.clipmap.
	if(step_size<cell_pitch*.75 || (step_size>cell_pitch*3. && step_size<cell_pitch*5.))edge*=.75;
	else if(step_size<cell_pitch*3.)edge*=144./224.;
	// Collapse odd world cells onto their even neighbour. The last
	// two cells already match the next ring, even mid-way through a snap.
	float big=pitch*2.;
	vec2 b=floor(a/big)*big;
	vec2 p=mix(a,b,smoothstep(52.,70.,edge));
	// Adjacent vertices can be two pitches apart after the ring morph.
	// Leave a full triangle and a numerical guard around the footprint.
	// Never trim the independent light-space caster to the rider's view.
	if(!caster && outside_view(p-CAMERA_POSITION_WORLD.xz,4.*pitch+.04,INV_VIEW_MATRIX,PROJECTION_MATRIX)){
		VERTEX=vec3(p.x,0.,p.y);
	}else if(caster && step_size>3.){
		// The two outlying shadow rings need only the immutable survey.
		// Leave the inner seam at the same elevation as the regular caster.
		VERTEX=vec3(p.x,base(p)-.137,p.y);
	}else{
		groove=offset(p);
		// Match Sand.tire_height on churned sand, including across atlas tiles.
		// Use the same filtered height in the colour and shadow passes.
		float blend_patch=smoothstep(.058,.11,abs(groove))*coverage(p);
		if(blend_patch>0.){
			vec2 d=vec2(.5,-.5)*cell_pitch;
			float avg=.25*(offset(p+d.xx)+offset(p+d.xy)+offset(p+d.yx)+offset(p+d.yy));
			groove=mix(groove,avg,blend_patch);
		}
		float h=base(p)+groove;
		vec4 layer=geology(p);
		trail=layer.w;
		face=layer.yz;
		shadow=climate==5?solar_horizon(p,h-groove):layer.x;
		cloud=shade_at(vec3(p.x,h,p.y));
		// Increase the shading footprint continuously at range. Sampling only
		// on the clipmap steps reveals changes of resolution on long slopes.
		float span=distance(c,p);
		float gap;
		debris=talus(p,span,gap);
		// Blend several four-metre height samples on the slope behind each
		// crest. A two-sample gradient exposes the generator's repose steps.
		float radius=clamp(span*.016,mix(1.54,3.41,smoothstep(9.,71.,span)),41.);
		radius=mix(radius,.94+.004*span,face.x);
		vec2 e=vec2(max(radius,step_size*.58),0.);
		vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);

		soft_layer=.5;
		// Use a wider horizon to separate exposed ridgelines from hollows.
		// The constant world radius avoids rings when the clipmap advances.
		vec2 basin=vec2(17.,0.);
		float hollow=base(p+basin.xy)+base(p-basin.xy)+base(p+basin.yx)+base(p-basin.yx)-4.*(h-groove);
		bend_light=clamp(-hollow/14.,-1.,1.);
		float d=span<132.?trail_distance(p,trail):8.;
		vec2 grade=span<132.?trail_grade(p,d,in_canyon(p)?face.x:0.):vec2(1.,0.);
		if(span<107.){
			vec2 deposit=sheet(p);
			float zone=mix(drift_zone(p),-1.,playa(p));
			deposit.y=mix(deposit.y,zone>0.?.995:.08,.69*abs(zone));
			float blend=1.-smoothstep(32.,106.,span);
			h+=(deposit.x*grade.x-grade.y)*blend;
			soft_layer=mix(.5,mix(.08,deposit.y,grade.x),blend);
			vec2 r=vec2(max(.11,span*.012/ring_scale),0.);
			slope+=blend*grade.x*vec2(sheet(p-r.xy).x-sheet(p+r.xy).x,
			                   sheet(p-r.yx).x-sheet(p+r.yx).x)/(2.*r.x);
		}
		// Restrict the finest relief to where vertices can sample it. The normal
		// function continues gradually outward until the projected spacing is tiny.
		strength=(1.-smoothstep(.18,.59,length(slope)))*(1.-.88*playa(p));
		if(p.y< -1960.){
			vec2 zone=coast_material(textureLod(park_light,coast_uv(p),0.));
			strength*=smoothstep(3.,43.,zone.y)*(1.-smoothstep(.08,.66,abs(zone.x)));
		}
		// Raise actual vertices. Fade short waves into their mean height
		// before reaching the widest triangles. Keep this continuous across
		// levels so the same world coordinate has the same height at a seam.
#ifdef WOODLAND
		vec4 soil=vec4(0.);
		if(span<132.){
			float lod=log2(max(1.,span*.38));
			soil=loam_sample(p,lod);
			h+=(relief_sample(p,lod).x+soil.x)*(1.-smoothstep(44.,132.,span))*grade.x;
		}
#else
		if(span<132.)h+=relief_sample(p,log2(max(1.,span*.38))).x*(1.-smoothstep(44.,132.,span))*grade.x;
#endif
		h+=rolling_bed(p,d,span);
		float foot=gap<2.9?footing_bank(p,span):0.;
		if(foot>0.){
			h+=foot;
			vec2 r=vec2(max(.07,step_size*.6),0.);
			slope+=vec2(footing_bank(p-r.xy,span)-footing_bank(p+r.xy,span),
				footing_bank(p-r.yx,span)-footing_bank(p+r.yx,span))/(2.*r.x);
		}
		// Derive a continuous tangent at each grid point. Large quads on
		// outer rings must not leave triangle-shaped facets in raking light.
		if(span<21. && (d<5.7 || yard(p)>0. || basin_track(p)>0. || playa(p)>0.)){
			vec2 r=vec2(clamp(span*.011,.024,.12),0.);
			float west=contact_level(p-r.xy,span);
			float east=contact_level(p+r.xy,span);
			float north=contact_level(p-r.yx,span);
			float south=contact_level(p+r.yx,span);
			slope+=vec2(west-east,north-south)*(.40/r.x)*(1.-smoothstep(10.,21.,span));
		}
		// The depth mesh cannot resolve individual grains. Keep actual ruts,
		// deposits and banks in both passes, and the short waves in colour.
		if(!caster && !economy && span<(balanced?9.:19.)){
			Bed bed=bed_at(p,d,h-groove,debris);
			float clean=(1.-smoothstep(.001,.017,abs(groove)))*(1.-pressure_at(p));
			if(bed.cover>.001)h+=clean*bed_height(p,bed,span);
			if(bed.cover<.999 && clean>0.){
				float spacing=max(1.,span*1.48/ring_scale);
				vec4 form=ripple_field(wind(p),log2(spacing));
				float crust=clean*(1.-bed.cover)*(1.-smoothstep(balanced?3.5:6.,balanced?9.:18.8,span));
				h+=form.z*strength*(.61+.73*soft_layer)*crust;
				if(spacing<23.)h+=irregular(wind(p),log2(max(5.,spacing*7.)))*crust*(1.-smoothstep(9.,23.,spacing));
			}
		}
		if(span<29.)h+=broken_bank(p,groove)*(1.-smoothstep(11.,29.,span));
#ifdef WOODLAND
		// Lift the mesh to standing water. A wheel then sits in it, and the
		// bank meets it on a level line.
		if(!caster && soil.w!=0. && span<60.)
			h+=max(0.,standing(soil.w,groove,coast_base(p),length(slope)))*(1.-smoothstep(38.,60.,span));
#endif
		// A coarse shadow triangle bridges small troughs. Recess only the
		// sand caster, increasing clearance with the sampling footprint.
		if(caster){
			float reach=span/ring_scale;
			h-=.002+.045*smoothstep(1.,13.,reach)+.09*smoothstep(13.,65.,reach);
		}
		local_ground=p-c;
		wp=vec3(p.x,h,p.y);
		VERTEX=wp;
		// Replace only the distant solid rock with the two-metre survey.
		// Moving sand, wet edges and the entire contact area stay live.
		if(face.x>.012 && p.y< -1960. && ((p.x> -919. && p.x< -363.) || (p.x>401. && p.x<929.))){
			float range=distance(p,MAIN_CAM_INV_VIEW_MATRIX[3].xz);
			float crest=smoothstep(.045,.63,face.x)*smoothstep(25.,42.,range);
			crest*=1.-smoothstep(1020.,1290.,range);
			VERTEX.y-=max(0.,h-.28)*crest;
		}
		// Refraction over sun-baked distant crests. Keep the contact
		// surface untouched, and freeze the shimmer with the desert clock.
		if(span>105. && dust_front.w>0.){
			float ripple=textureLod(cloud_cells,p*.0042+air_mass.xy*.007,1.).r-.5;
			VERTEX.y+=ripple*dust_front.w*smoothstep(105.,450.,span)*min(1.65,span*.0028);
		}
		ambient_cut=contact_occlusion(wp);
		NORMAL=normalize(vec3(slope.x,1.,slope.y));
		TANGENT=normalize(vec3(1.,-slope.x,0.));
		BINORMAL=normalize(cross(NORMAL,TANGENT));
	}
}

void fragment(){
	vec2 p=wp.xz;
	vec2 q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	horizon_blend=smoothstep(48.,97.,dist);
	vec2 dx=dFdx(local_ground), dy=dFdy(local_ground);
	vec2 vertical=vec2(dFdx(wp.y),dFdy(wp.y));
	vec2 wx=vec2(dot(dx,across),dot(dx,downwind));
	vec2 wy=vec2(dot(dy,across),dot(dy,downwind));
	// The longest axis of the projected pixel also includes wall height.
	// A diagonal grazing view can span more than either screen derivative.
	float xx=dot(dx,dx)+vertical.x*vertical.x;
	float yy=dot(dy,dy)+vertical.y*vertical.y;
	float xy=dot(dx,dy)+vertical.x*vertical.y;
	float footprint=pixel_filter*sqrt(.5*(xx+yy+sqrt(max(0.,(xx-yy)*(xx-yy)+4.*xy*xy))));
	// An area estimate alone resolves impossible detail on grazing slopes.
	float texel=mix(sqrt(abs(dx.x*dy.y-dx.y*dy.x)),footprint,.42);
	float coarse=1.-smoothstep(.012,.069,mix(texel,footprint,.72));
	// Keep one-pixel flecks out of the spatial upscaler, particularly
	// at grazing angles where the two derivatives differ the most.
	float fine=1.-smoothstep(.0017,.007,mix(texel,footprint,.68));
	vec2 slope=vec2(0.);
	float cut=groove;
	float compact=0.;
	vec2 floor_state=vec2(0.);
	float lip=0.;
	float weight=coverage(p);
	if(distant_coverage(p)>0.){
		vec2 d=vec2(cell_pitch*mix(2.1,.74,weight),0.);
		vec4 edge=vec4(offset(p-d.xy),offset(p+d.xy),offset(p-d.yx),offset(p+d.yx));
		slope=(edge.xz-edge.yw)/(2.*d.x);
		cut=offset(p);
		if(cut>.0004){
			float dim=1.-smoothstep(11.,29.,length(local_ground));
			slope+=dim*vec2(
				broken_bank(p-d.xy,edge.x)-broken_bank(p+d.xy,edge.y),
				broken_bank(p-d.yx,edge.z)-broken_bank(p+d.yx,edge.w))/(2.*d.x);
		}
		if(weight>0.){
			vec3 uvw=patch_uv(p);
			if(uvw.z>=0.){
				compact=textureLod(density_grid,uvw,0.).r*weight;
				floor_state=textureLod(substrate_grid,uvw,0.).rg*weight;
			}
		}
		lip=clamp((dot(edge,vec4(.25))-cut)*mix(18.,37.,weight),-.68,1.);
	}
	float trench=smoothstep(.002,mix(.032,.051,weight),-cut);
	float bank=smoothstep(.002,.037,cut);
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
	// Sample the surrounding bank over a wider footprint than the normal.
	// A piled shoulder cuts off more of the sky seen from the rut floor.
	float cavity=0.;
	float rim_light=0.;
	if(weight>0. && abs(cut)>.002 && coarse>0.){
		vec2 r=vec2(cell_pitch*3.6,0.);
		vec4 bank_h=vec4(offset(p-r.xy),offset(p+r.xy),offset(p-r.yx),offset(p+r.yx));
		vec4 rise=clamp((bank_h-vec4(cut))/.14,-1.,1.);
		float mean=dot(rise,vec4(.25));
		cavity=coarse*max(0.,mean);
		rim_light=coarse*max(0.,-mean);
	}
	vec2 coast=vec2(0.,384.);
	if(p.y< -1960.)coast=coast_material(textureLod(park_light,coast_uv(p),0.));
#ifdef WOODLAND
	// The woodland bed carries its own relief at full strength, so hummocks and
	// the worn bank keep their edges after the mesh gets too coarse for them.
	vec4 loam=vec4(0.);
	float pool=-1.;
	if(coast.x>.10 && dist<150.){
		float level=coast_base(p);
		loam=loam_at(p,log2(max(1.,mix(texel,footprint,.26)*32.)),coast.x,level);
		loam.yz*=1.-smoothstep(70.,150.,dist);
		vec3 lie=mat3(INV_VIEW_MATRIX)*NORMAL;
		NORMAL=normalize(NORMAL-TANGENT*loam.y+BINORMAL*loam.z);
		// Water stands in hollows and in ruts cut below the water table.
		if(loam.w!=0.){
			pool=standing(loam.w,cut,level,length(lie.xz));
		}
	}
#endif
	vec2 bump=slope*.97;
	// Indirect light and screen-space occlusion see the surface and rut
	// walls. Keep sub-centimetre grain normals for sun and headlights so
	// the normal prepass need not run the scan and saltation samplers.
	vec3 bed_normal=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
	// The high resolution rings resolve the trail field. At distance the
	// projected texel footprint grows, so fetch the survey at the pixel
	// instead of losing thin, winding trails between the vertices.
	float trace=trail;
	if(dist>31.)trace=mix(trace,sundial(p).y,smoothstep(31.,90.,dist));
	Bed ground=bed_at(p,trail_distance(p,trace),wp.y-groove,debris);
	// The loose cap goes first. Live banks and cuts must still expose the
	// movable, moist substrate, including ruts received over the network.
	float cap=ground.cover*(1.-smoothstep(.002,.052,abs(cut)))*(1.-.61*contact);
	bool show_sand=cap<.989 && abs(coast.x)<.76;
	// Only wide, irregular mineral deposits survive in the far field.
	// Rotate and bend their coordinates independently of the ripples.
	vec2 stone=vec2(.78*q.x+.626*q.y,.78*q.y-.626*q.x);
	float wash=bed_noise(stone*.0021);
	vec2 drift=vec2(wash-.5,bed_noise(q*.0031)-.5);
	float iron=bed_noise(q*.0077+drift*1.7);
	float detail=(balanced ? 1.-smoothstep(65.,220.,dist) : 1.-smoothstep(88.,420.,dist))*(1.-smoothstep(.11,1.14,texel));
	float streak=0.;
	float band=.5;
	float patch=0.;
	if(detail>0.){
		vec2 local=q+drift*13.;
		band=bed_noise(local*vec2(.046,.137)+wash*11.);
		streak=bed_noise(local*vec2(.157,.376)+band*1.71)-.5;
		float lamina=bed_noise(local*vec2(.051,.41)+vec2(iron*8.,band*1.84))-.5;
		float crest=bed_noise(local*vec2(.41,.083)+band)-.5;
		patch=mix(crest,lamina,strength)*detail;
	}
	// Low-contrast, wind-scoured sand sheets retain detail at distance.
	float mantle=bed_noise((stone+drift*62.)*.018+iron*1.55);
	float mineral=bed_noise(stone*.052+vec2(mantle,iron)*2.36);
	float variation=((mantle-.5)*.223+(mineral-.5)*.134)*(1.-smoothstep(2.,12.,footprint));
	float lightness=clamp(.394+variation+(wash-.5)*.304+(iron-.5)*.183+patch*.076+wp.y*.00129,0.,1.);
	// Warm iron-rich sand sits low, pale quartz is sorted onto the brinks.
	lightness=clamp(lightness+.218*bend_light,0.,1.);
	vec3 sand=mix(vec3(.316,.146,.056),vec3(.798,.551,.303),lightness);
	sand*=shore_sand(p.y);
	// Long cross-beds of coarse iron-rich material in sheltered hollows,
	// with brighter, finer sand swept onto the windward side.
	float basin=smoothstep(-.14,.73,-bend_light+.43*(iron-.54));
	float sorting=mix(-.42,.63,band)+.64*(mineral-.5)+.34*(mantle-.5);
	sorting*=1.-smoothstep(.79,3.1,texel);
	sand*=vec3(1.)+vec3(.108,.133,.17)*sorting;
	sand=mix(sand,sand*vec3(.80,.74,.69),basin*.70);
	sand*=1.+min(0.,bend_light)*.11;
	// Fluvial stains fill the lee of the low cross-beds. The sorting
	// follows elevation contours while crosswind breaks up the edges.
	float grain_tint=1.+patch*.138+detail*((band-.5)*.169+streak*.107);
	// Carry the slopes and hollows of the deposits through to the lighting.
	// At long range the pixel footprint filters ridges into broad lobes.
	float relief_weight=1.-smoothstep(23.,88.,length(local_ground));
	float shelter_bed=0.;
	if(relief_weight>0.){
		vec4 bed=relief_sample(p,log2(max(1.,mix(texel,footprint,.26)*32.)));
		// The bed's own height still bends the silhouette. Light only its broad
		// lobes, so the small eddies stay underneath the wind ripples.
		bump-=bed.yz*relief_weight*(.15+.26*strength);
		shelter_bed=min(1.,bed.w)*relief_weight*(.22+.36*strength);
	}
	// Mottled, wind-packed slip faces and rougher loose sand. Stagger
	// filters so larger grains pass through to the middle distance.
	float ruffle=1.-smoothstep(.11,1.21,texel);
	float near_grain=1.-smoothstep(.017,.080,texel);
	if(balanced){
		near_grain*=1.-smoothstep(14.,31.,dist);
	}
	float sparkle=0.;
	if(show_sand && ruffle>.001 && !balanced){
		float ravine=soft(stone*.091+drift*3.);
		vec2 bend=vec2(mantle,iron)*.221;
		vec3 pocket=minerals(q*.084+bend,wx*.084,wy*.084);
		float turnover=.28+.64*smoothstep(.13,.91,band+.31*ravine);
		float rough=turnover*ruffle*(1.-.83*contact)*(.55+.43*strength);
		bump+=(pocket.x*across-pocket.y*downwind)*rough*.097;
		grain_tint+=rough*(pocket.z*.513+.031*ravine);
	}
	if(show_sand && near_grain>.001){
		vec3 bed=minerals(q*.49,wx*.66,wy*.66);
		float loose=clamp(.86-.6*contact+.45*bank+.29*fill-.41*wet,.22,1.31);
		float scuff=near_grain*loose*(.52+.27*soft_layer);
		bump+=(bed.x*across-bed.y*downwind)*scuff*.391;
		grain_tint*=clamp(1.+scuff*(bed.z*.95-.062*abs(bed.x+bed.y)),.40,1.53);
	}
	// Wind-sorted, coarser mineral clusters. Ruts concentrate darker
	// ballast on the scarp, leaving fine material in the compacted bed.
	if(!balanced && !economy && show_sand && fine>0.){
		vec2 uv=q*1.817;
		vec3 scatter=minerals(uv,wx*2.52,wy*2.52);
		float quartz=fine*(1.-.65*wet)*(1.-.54*contact);
		float shade=smoothstep(.025,.153,-scatter.z);
		grain_tint+=quartz*(scatter.z*1.22-.122*shade);
		bump+=quartz*(across*scatter.x-downwind*scatter.y)*.59;
	}
	// The fine ridges go flat where tires cut, smear or cover them.
	// Filter over the projected footprint as each ridge drops below a pixel.
	float shelter=0.;
	vec2 comb_slope=vec2(0.);
	float ripples=1.-smoothstep(.036,.115,texel);
	if(show_sand){
		// Wind keeps combing a dune until the slope starts to avalanche.
		float open=clean*smoothstep(.015,.27,strength)*(.72+.42*soft_layer);
		if(ripples>0.){
			vec4 form=crests_seen(q,RIPPLE,wx,wy);
			float amount=ripples*open*ripple_cover(q);
			comb_slope+=form.xy*amount;
			bump+=(form.x*across+form.y*downwind)*amount*1.34;
			shelter=clamp(form.w*amount,0.,.61);
			grain_tint*=1.+amount*(form.z*5.4-.17*form.w);
		}
		// Coarser ridges stand farther apart. Bring them up as the hand-wide
		// ripples below them fall under a pixel, so a slope keeps its grain
		// all the way back to the skyline.
		float ridges=smoothstep(4.,11.,dist)*(1.-smoothstep(.24,.95,texel));
		if(ridges>0.){
			vec4 form=crests_seen(q,MEGARIPPLE,wx,wy);
			float amount=ridges*open*mix(.17,.66,smoothstep(7.,46.,dist))*(.32+.68*smoothstep(.31,.63,mantle));
			comb_slope+=form.xy*amount;
			bump+=(form.x*across+form.y*downwind)*amount;
			shelter=max(shelter,form.w*amount*.52);
			grain_tint*=1.+amount*(form.z*1.32-.10*form.w);
		}
		float sheets=smoothstep(31.,120.,dist)*(1.-smoothstep(1.6,6.4,texel));
		if(sheets>0.){
			vec4 form=crests_seen(q,SANDSHEET,wx,wy);
			float amount=sheets*open*(.18+.42*smoothstep(.36,.66,wash));
			bump+=(form.x*across+form.y*downwind)*amount;
			grain_tint*=1.+amount*form.z*.17;
		}
	}
	if(coarse>0.){
		// Small clumps, sub-pebble grains and the occasional sun glint.
		float clump=noise(q*vec2(16.,22.)+streak*2.)-.5;
		float fleck=0.;
		float quartz=0.;
		if(fine>0.){
			fleck=(noise(q*64.)-.5)*(1.-smoothstep(.004,.009,footprint));
			quartz=(noise(q*114.+vec2(3.,7.))-.5)*(1.-smoothstep(.002,.005,footprint));
		}
		vec2 grit=vec2(fleck,quartz);
		// Loose clods keep a granular edge. The pressure map burnishes
		// the bottom of the rut even after wind has softened its profile.
		float loose=clamp(1.-contact*.73+.28*bank-.29*wet+.2*fill,0.,1.28);
		bump+=(coarse*vec2(clump,-clump)*.053+fine*grit*.156)*loose;
		grain_tint+=coarse*clump*.055+fine*(fleck*.131+quartz*.108);
		// Sparse mineral fragments at millimetre scale, fixed to the ground.
		float small=1.-smoothstep(.001,.003,footprint);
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
	float rock_shade=0.;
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
		if(p.y< -1960.){
			// Marine stacks expose dark fractured rock. Salt, iron and
			// marine growth leave bands through the tidal range.
			float layers=bed_noise(vec2(.119*uv.x,2.71*level+.35*rust));
			float stripe=smoothstep(.53,.81,.46*layers+.31*shale+.23*rust);
			float spray=1.-smoothstep(.3,2.16,wp.y+.38*shale+.81*bed);
			float ore=bed_noise(p*.314+.46*vec2(mantle,mineral));
			float stain=bed_noise(p*.038+ore*.42);
			vec3 basalt=mix(vec3(.066,.063,.060),vec3(.150,.120,.094),stain);
			basalt=mix(basalt,vec3(.19,.182,.166),.22*limestone+.15*stripe);
			red=basalt*(.41+.81*ore+.28*streaks+.21*shale-.23*seam-.12*stripe);
			red=mix(red,red*vec3(.31,.46,.33),spray);
			rock=smoothstep(.034,.55,-coast.x+.15*(streaks-.5)+.074*(shale-.5));
		}
		float coverage=rock*(1.-smoothstep(53.,147.,dist))*clean;
		if(coverage>.001){
			vec3 n=mat3(INV_VIEW_MATRIX)*NORMAL;
			vec3 px=vec3(dx.x,vertical.x,dx.y),py=vec3(dy.x,vertical.y,dy.y);
			Outcrop wall;
			if(p.y< -1960.)wall=cliff_surface(wp,n,px,py,mantle,mineral,estuary_map,estuary_map,vec3(10.,11.,2.));
			else wall=cliff_surface(vec3(at.x,wp.y,at.y),n,px,py,mantle,mineral,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
			red*=mix(vec3(1.),wall.tint,coverage);
			if(p.y< -1960.){
				Joints joints=rock_joints(wp,n,px,py);
				wall.slope+=joints.slope;
				red*=mix(1.,(1.-.55*joints.crack)*(1.+.42*joints.tone),coverage);
				wall.occlusion=min(.85,wall.occlusion+.45*joints.crack);
			}
			NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*wall.slope*coverage);
			rock_shade=wall.occlusion*coverage;
		}
		float hard=smoothstep(.30,.68,rock);
		if(p.y> -1960. && hard>.01){
			Beds beds=canyon_beds(wp,level,mat3(INV_VIEW_MATRIX)*NORMAL,mix(texel,footprint,.5),
				vec3(dx.x,vertical.x,dx.y),vec3(dy.x,vertical.y,dy.y));
			float exposed=hard*clean;
			NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*beds.slope*exposed);
			bed_normal=normalize(bed_normal+mat3(VIEW_MATRIX)*beds.slope*exposed);
			red*=mix(1.,(1.+.72*beds.tone)*(1.-.55*beds.shade),hard);
			rock_shade=max(rock_shade,beds.shade*exposed);
		}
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
	float disturbed=smoothstep(.001,.026,abs(cut));
	if(disturbed*coarse>.001){
		float amount=disturbed*coarse;
		float wall=smoothstep(.23,1.13,length(slope));
		vec2 s=abs(slope)+.001;
		float pebbles=mix(noise(wp.xy*vec2(38.,29.)),noise(wp.zy*41.),s.x/(s.x+s.y));
		float fragments=noise(q*31.+pebbles*.78);
		float scatter=mix(fragments,pebbles,wall);
		float loose=min(1.,fill+.78*bank+.41*wall);
		float fracture=smoothstep(.44,.82,scatter)*(1.-.44*wet);
		// Faces break into chips at two scales. Their hard lit edges sit
		// above a more porous, rough shoulder, with a finer pressed floor.
		vec2 flake=vec2(noise(wp.xy*48.+pebbles),noise(wp.zy*59.+fragments));
		float broken=clamp(1.17*bank+.64*wall+.53*fill,0.,1.);
		bump+=(vec2(fragments,pebbles)-.5)*amount*(.119+.43*loose);
		bump+=fine*amount*(flake-.5)*(.085+.31*broken);
		grain_tint+=fine*broken*amount*(flake.x+flake.y-1.)*.23;
		grain_tint+=amount*((scatter-.5)*.25+.133*loose*(fracture-.46));
	}
	// Resolve pebble shoulders and tiny contact shadows in sand only.
	// Project loose grains over a fracture without hardening a track.
	float occluded=rock_shade;
	float skin_end=balanced?9.:44.;
	if(!economy && show_sand && dist<skin_end && texel<.065 && face.x<.93){
		float fresnel=(1.-smoothstep(balanced?3.5:12.,skin_end,dist))*(1.-smoothstep(.012,.064,texel));
		float skin=clamp(.31+.69*clean+.62*bank-.31*compact,0.,1.)*fresnel;
		vec2 sun_uv=vec2(dot(across,key_ray.xz),dot(downwind,key_ray.xz));
		sun_uv/=max(.001,length(sun_uv));
		SandLight grains=grains_light(q,wx*1.42,wy*1.42,sun_uv,log2(max(1.,texel*1290.)));
		sand*=max(vec3(.52),vec3(1.)+skin*grains.tint);
		occluded+=skin*clamp((grains.shade-.14*abs(key_ray.y))*3.1,.0,.7);
		grain_tint*=1.-skin*clamp(grains.pit*2.46,-.17,.47)*.49-.47*occluded;
		bump*=1.-.24*skin;
		bump+=(across*grains.slope.x+downwind*grains.slope.y)*skin;
		// Use the geometry normal for the largest edges, especially on
		// raised banks, without flattening the wind relief at a distance.
		// Use derivatives taken before divergence, also on Vulkan.
		vec3 area=cross(vec3(dx.x,vertical.x,dx.y),vec3(dy.x,vertical.y,dy.y));
		vec3 geom=mat3(VIEW_MATRIX)*area*inversesqrt(max(1.e-16,dot(area,area)));
		if(dot(geom,NORMAL)<0.)geom=-geom;
		NORMAL=normalize(mix(NORMAL,geom,(.045+.125*bank)*skin));
	}
	float bed_rough=.87;
	if(cap>.001){
		Aggregate grit=ground_light(p,ground,dx,dy,dist,key_ray);
		vec3 rock=grit.colour;
		if(ground.layer==CRUST)rock*=mix(vec3(1.),sand/vec3(.744,.615,.452),.65);
		sand=mix(sand,rock*(1.-.16*debris*debris),cap);
		float actual=cap*(1.-smoothstep(6.,22.,dist));
		bump=mix(bump,slope*.97+grit.slope*(1.-.25*actual),cap);
		bed_rough=mix(.87,grit.roughness,cap);
		grain_tint=mix(grain_tint,1.+(mantle-.5)*.15+patch*.065,cap*.93);
		occluded=mix(occluded,grit.shade,cap);
		shelter_bed*=1.-cap;
		shelter*=1.-cap;
		sparkle*=1.-cap*.78;
	}
	float shore_gloss=0.;
	vec2 forest_light=vec2(0.);
	if(p.y< -1888. && p.y> -2784. && coast.y>31.){
		float fade=smoothstep(economy?22.:37.,economy?43.:65.,dist);
		forest_light=woodland_light(p,fade,mantle);
	}
	branch_shadow=forest_light.y*.86;
	if(p.y< -1960. && (wp.y<1.85 || abs(coast.x)>.026)){
		ShoreSkin skin=shore_skin(coast,wp,dx,dy,dist,cut,contact,length(slope),mineral,mantle,coarse,
			sand,bump-slope*.97,bed_rough,
#ifdef WOODLAND
			loam);
#else
			vec4(0.));
#endif
		sand=skin.colour;
		bump=slope*.97+skin.slope;
		bed_rough=skin.roughness;
		shore_gloss=skin.gloss;
		occluded=max(occluded,skin.occlusion);
		float peat=smoothstep(.09,.68,coast.x);
		grain_tint=mix(grain_tint,1.,peat*.92);
		bed_normal=normalize(bed_normal+peat*.39*(TANGENT*skin.slope.x-BINORMAL*skin.slope.y));
	}
#ifdef WOODLAND
	// Saturated soil darkens and smooths before the first film of water.
	float seep=smoothstep(-.034,.0,pool);
	float puddle=smoothstep(.0,.0035+.5*texel*length(loam.yz),pool);
	if(seep>0.){
		sand*=1.-.42*seep;
		bed_rough=mix(bed_rough,.33,.8*seep);
		shore_gloss=max(shore_gloss,.7*seep);
		bump*=1.-.45*seep;
	}
	if(puddle>0.){
		// Tannin and stirred silt hide the bed within a hand's depth.
		vec3 tannin=mix(vec3(.030,.021,.011),vec3(.066,.043,.023),contact);
		sand=mix(sand,mix(sand*.62,tannin,1.-exp(-34.*pool)),puddle);
		vec2 breeze=vec2(noise(p*7.+surf_seconds*.9),noise(p*7.3-surf_seconds*.8+31.))-.5;
		vec3 calm=mat3(VIEW_MATRIX)*normalize(vec3(breeze.x*.030,1.,breeze.y*.030));
		bed_normal=normalize(mix(bed_normal,calm,puddle));
		bump*=1.-puddle;
		occluded*=1.-puddle;
		bed_rough=mix(bed_rough,.045,puddle);
		grain_tint=mix(grain_tint,1.,puddle);
		shore_gloss=max(shore_gloss,puddle);
	}
#endif
	sand*=1.-.24*forest_light.x;
	occluded=max(occluded,.5*forest_light.x);
	grain_normal=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
#ifdef WOODLAND
	grain_normal=normalize(mix(grain_normal,bed_normal,puddle));
#endif
	// Restore the lee and stoss grades where a clipmap triangle spans
	// both sides of a coastal ridge. The visible crest and its cast shadow
	// still use the displaced geometry. Fade at the inland survey boundary.
	if(p.y< -1740. && p.y> -2730. && abs(coast.x)<.68 && coast.y>162.){
		float crest=smoothstep(162.,350.,coast.y)*(1.-smoothstep(-1960.,-1740.,p.y))
			*(1.-smoothstep(.14,.68,abs(coast.x)))*(1.-cap);
		float signal=smoothstep(12.,49.,dist)*(1.-smoothstep(1.71,6.2,texel))*crest;
		vec3 grade=NORMAL;
		if(signal>.001){
			vec2 uv=coast_uv(p);
			vec2 off=vec2(.72)/vec2(2048.,7168.);
			vec2 derived=vec2(textureLod(park_height,uv-vec2(off.x,0.),0.).r-
				textureLod(park_height,uv+vec2(off.x,0.),0.).r,
				textureLod(park_height,uv-vec2(0.,off.y),0.).r-
				textureLod(park_height,uv+vec2(0.,off.y),0.).r)*(255.99609375/2.88);
			vec3 corrected=mat3(VIEW_MATRIX)*normalize(vec3(derived.x,1.,derived.y));
			grade=normalize(mix(NORMAL,corrected,signal));
			grain_normal=normalize(grain_normal+grade-NORMAL);
		}
		vec3 world_grade=mat3(INV_VIEW_MATRIX)*grade;
		// Angled winds sweep a pale strip up to the break. The freshly
		// disturbed avalanching face still holds a little moisture.
		float slide=smoothstep(.294,.494,length(world_grade.xz));
		float scar=crest*slide*(1.-smoothstep(.61,2.74,texel));
		float pale=clamp(.86*bend_light,0.,1.)*crest*(1.-slide);
		sand*=vec3(1.)+pale*vec3(.032,.068,.086)
			-scar*vec3(.132,.224,.269)*(.36+.8*mantle+.46*streak);
	}
	NORMAL=bed_normal;
	// Finer loose deposits catch more light. Tire-compacted floors stay
	// darker and smooth while displaced shoulders expose fresh grains.
	float clods=coarse>0. ? (noise(q*13.)-.5)*coarse : 0.;
	float tone=1.+(soft_layer-.5)*.104-mix(.32,.194,weight)*trench+bank*(.018+.54*clods);
	// On a churned wall read back the grain-scale fracture edges across
	// the cut. A pressed floor loses the brittle plates on its shoulders.
	if(disturbed*coarse>.003){
		vec2 wall_uv=vec2(.77*q.x+.42*q.y,.49*q.x-.91*q.y+wp.y*.73);
		vec4 lumps=textureGrad(wind_forms,wall_uv*.33,wx*.33,wy*.33);
		float flake=disturbed*coarse*(1.-contact*.89)*smoothstep(.04,.76,length(slope)+bank*.34);
		tone+=flake*((lumps.b-.5)*1.02-(1.-lumps.a)*.591);
	}
	// Light passes further into damp grains. A freshly exposed seam reads
	// as dark ochre. The sides of a cut carry thin, broken mineral lenses.
	float exposed=firm*clamp(.46+1.35*length(slope),0.,1.);
	if(exposed>.002 && coarse>0.){
		float layers=noise(vec2(.92*q.x+.35*q.y,(wp.y+mantle*.22)*41.));
		tone+=coarse*exposed*((layers-.5)*.21+.092*clods);
	}
	sand*=mix(vec3(1.),vec3(.704,.531,.397),wet);
	tone*=1.-.137*firm+.046*fill;
	tone*=(1.-.217*contact)*(1.-lip*.377);
	// The indirect term is shaded more strongly than direct sun.
	sand*=vec3(1.)-shelter_bed*vec3(.17,.15,.12);
	sand*=vec3(1.)-ambient_cut*vec3(.71,.632,.55);
	sand*=1.+.041*bank+.053*fill+.13*rim_light;
	sand*=mix(vec3(1.),vec3(.72,.68,.62),cavity);
	// Freshly turned dry sand is paler and scatters the lower sky.
	float sift=clamp(.78*bank+.63*fill+.41*rim_light,0.,1.)*(1.-wet);
	sand=mix(sand,sand*vec3(1.06,1.12,1.18),sift);
	sand=mix(sand,vec3(.396,.187,.078),contact*.14);
	// Grain-scale skylight loss at the toe of disturbed banks.
	tone*=1.-.16*bank*coarse*(1.-max(0.,dot(grain_normal,mat3(VIEW_MATRIX)*key_ray)));
	ALBEDO=sand*clamp(grain_tint,.20,1.88)*max(.085,tone);
	ROUGHNESS=clamp(bed_rough-.036*bank-.204*contact-.27*wet-.31*sparkle,.31,.97);
	SPECULAR=.228+.18*wet;
	if(shore_gloss>0.){
		float polish=.136;
#ifdef WOODLAND
		polish=mix(.136,.045,puddle);
#endif
		ROUGHNESS=mix(ROUGHNESS,max(polish,bed_rough-.07*contact),shore_gloss);
		SPECULAR=mix(SPECULAR,.49,shore_gloss);
#ifdef WOODLAND
		// Seen low, wet ground among trees mirrors the wood and not the sky.
		float peat=smoothstep(.12,.62,coast.x);
		float rise=dot(mat3(INV_VIEW_MATRIX)*VIEW,vec3(0.,1.,0.));
		float trees=peat*(.88*(1.-smoothstep(.10,.38,rise))+.62*forest_light.x);
		SPECULAR*=1.-min(.88,trees);
#endif
	}
	// Saturated silt darkens and picks up a wet sheen as ruts reach
	// the water table. Match Wash.Sample on the actual displaced mesh.
	if(flooded && abs(p.x-12868.)<148. && wp.y<44.73){
		vec2 delta=(p-vec2(12868.,260.))*vec2(1.,1.45);
		if(dot(delta,delta)<148.*148.){
			float mud=1.-smoothstep(44.05,44.73,wp.y);
			float film=1.-smoothstep(44.,44.25,wp.y+.055*(mantle-.5));
			ALBEDO*=mix(vec3(1.),vec3(.165,.184,.193),mud);
			ROUGHNESS=mix(ROUGHNESS,.45-.24*film,mud);
			SPECULAR+=.24*film;
		}
	}
	AO=(1.-trench*.24-.35*max(0.,lip))*(1.-.67*face.y)*(1.+.22*min(bend_light,0.));
	// Open shade is not flat: the lee of each ripple turns away from the
	// brighter half of the sky. This only reaches the indirect light.
	AO*=.93-clamp(1.15*comb_slope.y+.4*comb_slope.x,-.07,.34);
	AO=clamp(AO*(1.-.74*occluded)*(1.-.54*shelter_bed)*(1.-.56*cavity)*(1.-.79*ambient_cut)*(1.-.76*shelter),.043,1.);
	// Glints are part of the light pass, so they respect light angle,
	// occlusion and headlights. No emissive sparkle on a dark night.
}

void light(){
	// Blend smoothly into the precomputed sun horizon beyond the riders.
	float near_shadow=mix(ATTENUATION,1.,horizon_blend);
	float visibility=ATTENUATION;
	if(LIGHT_IS_DIRECTIONAL){
		visibility=(1.-smoothstep(.022,.59,shadow))*min(near_shadow,1.-branch_shadow)*(1.-cloud);
		if(climate==3) visibility=mix(visibility,1.,.56);
	}
	float cosine=max(0.,dot(grain_normal,LIGHT));
	// Sunlit crowns pass a little warm light down to the forest floor.
	if(LIGHT_IS_DIRECTIONAL)DIFFUSE_LIGHT+=LIGHT_COLOR*vec3(.060,.064,.042)*branch_shadow/PI;
	// Loose grains scatter light back toward the source. Packed tracks
	// have a narrower sheen, strongest along a raking headlight.
	float pressure=1.-smoothstep(.56,.842,ROUGHNESS);
	float grazing=smoothstep(.018,.54,cosine);
	float retro=pow(max(0.,dot(LIGHT,VIEW)),6.);
	float edge=pow(1.-clamp(dot(grain_normal,VIEW),0.,1.),4.);
	float scatter=.96+(.23*retro+.039*edge)*(1.-.69*pressure);
	vec3 ochre=mix(vec3(1.,.902,.815),vec3(1.),grazing);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ochre*(visibility/PI)*cosine*scatter;
	float spec=pow(max(dot(normalize(VIEW+LIGHT),grain_normal),0.),mix(21.,91.,pressure));
	float flash=smoothstep(.30,.48,1.-ROUGHNESS)*pow(max(dot(reflect(-LIGHT,grain_normal),VIEW),0.),7.);
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*vec3(1.,.925,.73)*.078*flash;
#ifdef WOODLAND
	// Standing water returns the sun itself, not a broad sheen.
	if(ROUGHNESS<.13)SPECULAR_LIGHT+=visibility*LIGHT_COLOR*(.05+.95*edge)*2.4
		*pow(max(dot(normalize(VIEW+LIGHT),grain_normal),0.),1300.)*(1.-smoothstep(.06,.13,ROUGHNESS));
#endif
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*((.012+.039*pressure)*spec+.011*edge)*cosine;
}
