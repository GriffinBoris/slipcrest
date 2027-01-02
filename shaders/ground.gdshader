shader_type spatial;
render_mode cull_back, world_vertex_coords;
// The ground under every rider. The survey says what it is made of. Only the
// sand simulation writes the deformation, compaction and substrate channels.
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/slickrock.gdshaderinc"
#include "res://shaders/soils.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
#include "res://shaders/canopy.gdshaderinc"
#include "res://shaders/lumps.gdshaderinc"
#include "res://shaders/holes.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/in_view.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
// RG are the slopes of packed grit and B its shade.
uniform sampler2D mineral_relief : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D silt_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D silt_n : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D silt_h : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_albedo : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_n : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shoal_h : repeat_enable, filter_linear_mipmap_anisotropic;
#include "res://shaders/sand_patches.gdshaderinc"
#include "res://shaders/aeolian.gdshaderinc"
#include "res://shaders/drifts.gdshaderinc"
#include "res://shaders/hewn.gdshaderinc"
#include "res://shaders/basalt.gdshaderinc"
uniform float surf_seconds;
uniform bool economy=false;
uniform float pixel_filter=1.;
uniform float ring_share=1.;   // Of the seams. They draw in before the lean mesh takes over.

varying vec3 wp;
varying vec2 local_ground;
varying float groove;
varying float survey_high;   // The survey under it all. The steps of a wall go by its height.
varying float loose_layer;
varying float cloud;
varying vec2 relief_cover;
varying vec4 shade;   // Range past the shadow map, trees, lumps, then sun over the skyline.
// What sun and headlights see. NORMAL and ROUGHNESS only carry the shape of the
// bed and its water, so the pass that feeds contact shading stays cheap.
varying vec4 lit;     // Fine normal and roughness.

// Mean colours of the survey, by material. They keep a border crisp where the
// four-metre picture fades from one material to the next.
const vec3 PIGMENT[8]={vec3(.62,.38,.17),vec3(.231,.183,.054),vec3(.060,.056,.022),vec3(.076,.051,.026),
	vec3(.030,.025,.022),vec3(.591,.280,.132),vec3(.723,.669,.614),vec3(.107,.081,.051)};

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
	vec3 p=textureGrad(mineral_relief,u,dx,dy).rgb-average;
	vec3 q=textureGrad(mineral_relief,v,dx,dy).rgb-average;
	vec3 s=textureGrad(mineral_relief,r,dx,dy).rgb-average;
	return p*w.x+q*w.y+s*w.z;
}

// The mean of the bed over so many metres, from the smaller copies of the survey.
float mean_bed(vec2 p,float wide){
	vec3 uv=sheet_uv(p);
	return textureLod(island_height,fine_uv(p),log2(max(1.,.35*wide))).r*511.992188-64.
		+(uv.z>0.?textureLod(sheet_height,uv.xy,log2(max(1.,1.4*wide))).r*15.9997559-8.:0.)+carried_at(p);
}
// Points further apart than a road or a bench is wide would catch it only now and then, and
// every catch stands out of the hill as a white tooth. They take the mean of the ground around
// them, but not by the edge of a wall, where the mean goes on falling the wider one looks.
float far_bed(vec2 p,float mesh){
	float high=base(p),wide=1.6*mesh;
	vec4 when=vec4(7.,10.,.12,.3);
	// The benches of a quarry are narrower still, and only its sheets have them.
	if(sheet_uv(p).z>0.){
		when=vec4(2.4,4.,.25,.6);
		wide=1.12*mesh;
	}
	if(mesh<=when.x)return high;
	float near=mean_bed(p,wide);
	return mix(high,near,smoothstep(when.x,when.y,mesh)*(1.-smoothstep(when.z,when.w,abs(mean_bed(p,2.*wide)-near)/mesh)));
}

// The sun's shadow map has a box of its own for every step of distance. Each of them
// draws the whole mesh, and most of it lies outside.
bool outside_light(vec3 at,float margin,mat4 cam,mat4 proj){
	if(proj[3][3]!=1.)return false;
	vec2 seen_at=abs((proj*cam*vec4(at,1.)).xy);
	return any(greaterThan(seen_at,1.+margin*abs(vec2(proj[0][0],proj[1][1]))));
}

// Refraction over hot, distant ground. Keep the contact surface untouched, and freeze the
// shimmer with the ride's clock.
float shimmer(vec2 p,float span){
	if(span<=105. || dust_front.w<=0.)return 0.;
	float ripple=textureLod(cloud_cells,p*.0042+air_mass.xy*.007,1.).r-.5;
	return ripple*dust_front.w*(1.-storm_veil(p))*smoothstep(105.,450.,span)*min(1.65,span*.0028);
}

void vertex(){
	// A point of a tile from Walls.cs is where it belongs and knows its slope.
	bool tile=UV.x>5000.;
	vec2 c=MODEL_MATRIX[3].xz;
	// The depth mesh skips every other vertex. Anchor it to its own
	// lattice so its triangles cannot alternate across the visible sand.
	float step_size=abs(VERTEX.y);
	bool caster=VERTEX.y<0.;
	float pitch=caster?2.*step_size:step_size;
	vec2 a=(floor(c/pitch)+round((VERTEX.xz-c)/pitch))*pitch;
	// Each outer strip morphs to its neighbour after the inner seam. UV holds the
	// half width of the ring in cells, and of the next one.
	vec2 half_width=UV*vec2(step_size<6.?ring_share:1.,step_size<3.?ring_share:1.);
	float away=max(abs(a.x-c.x),abs(a.y-c.y))/step_size;
	// Drawn in, the seam of the next ring can begin within this one.
	if(away>.72*half_width.y){
		step_size*=2.;
		pitch*=2.;
		a=floor(a/pitch)*pitch;
		away=max(abs(a.x-c.x),abs(a.y-c.y))/step_size;
		half_width.x=.5*half_width.y;
	}
	float seam=smoothstep(.72,.97,away/half_width.x);
	// Distance between the points here, without a jump from ring to ring.
	float mesh=step_size*(1.+seam);
	// Collapse odd world cells onto their even neighbour. The last
	// two cells already match the next ring, even mid-way through a snap.
	float big=pitch*2.;
	vec2 b=floor(a/big)*big,p=mix(a,b,seam);
	// Adjacent vertices can be two pitches apart after the ring morph.
	// Leave a full triangle and a numerical guard around the footprint.
	// Never trim the shadow mesh to the rider's view, only to its own.
	// A post that ends early still shares its triangles with others, so every value is
	// written for each of them.
	local_ground=p-c;
	groove=survey_high=cloud=ambient_cut=0.;
	loose_layer=.5;
	relief_cover=vec2(0.);
	float low=caster?bed(p):0.;
	bool unseen=tile || (caster?outside_light(vec3(p.x,low,p.y),5.*pitch+3.,VIEW_MATRIX,PROJECTION_MATRIX)
		:outside_view(p-CAMERA_POSITION_WORLD.xz,5.*pitch+.04,INV_VIEW_MATRIX,PROJECTION_MATRIX));
	// Where a tile of fine ground draws, a ring only runs on under its border. The tile has a skirt
	// there, so no gap opens between the two. On that border no point may leave its place.
	float sunk=0.;
	bool gone=false,border=false;
	if(!caster && pitch>2. && !unseen){
		vec2 lie=walled(p,.1,c);
		border=lie.x>0. && lie.y>0.;
		if(lie.x>3.){
			float reach=(seam>0.?big:pitch)+.1;
			// Beside a tile that is left to the rings, a wall moves the points of both across the
			// border. There the rings run on further and stay up, or one could look through the wall.
			vec2 beside=walled(p,min(3.*big,.5*WALL_TILE),c);
			if(beside.x+beside.y>3.5){
				sunk=pitch;
				gone=walled(p,reach,c).x>3. && (pitch<30. || walled(p,.5*reach,c).x>3.);
			}
		}
	}
	unseen=unseen || gone;
	// Both ends of the way across a seam lie still, so nothing twitches on it.
	if(!unseen && !border){
		p=seam<=0.?settled(a,pitch,!caster):seam>=1.?settled(b,big,!caster):mix(settled(a,pitch,!caster),settled(b,big,!caster),seam);
		local_ground=p-c;
	}
	if(tile){
		vec2 far=abs(UV-10000.-patch_center)+.5*WALL_TILE;
		gone=max(far.x,far.y)<=walls_from;
		wp=VERTEX;
		local_ground=wp.xz-patch_center;
		survey_high=bed(wp.xz);
		cloud=shade_at(wp);
		VERTEX.y+=shimmer(wp.xz,length(local_ground));
	}else if(unseen){
		VERTEX=wp=vec3(p.x,low,p.y);
	}else if(caster && step_size>3.){
		// The two outlying shadow rings need only the immutable survey.
		// Leave the inner seam at the same elevation as the regular caster.
		survey_high=base(p);
		VERTEX=wp=vec3(p.x,survey_high-.137,p.y);
	}else{
		groove=offset(p);
		// Match Sand.tire_height on churned sand, including across atlas tiles.
		// Use the same filtered height in the colour and shadow passes.
		float blend_patch=smoothstep(.008,.045,abs(groove))*coverage(p);
		if(blend_patch>0.){
			vec2 d=vec2(.5,-.5)*cell_pitch;
			float avg=.25*(offset(p+d.xx)+offset(p+d.xy)+offset(p+d.yx)+offset(p+d.yy));
			groove=mix(groove,avg,blend_patch);
		}
		survey_high=far_bed(p,mesh);
		float h=survey_high+groove;
		// Widen the slope with the mesh, so a coarse ring has no facets.
		float span=distance(c,p);
		vec2 slope=lean_at(p,mesh);
		// Only the steps of a wall show from further away than its waves and roots, and only a
		// slope this steep can carry any.
		bool wall=length(slope)>.3;
		if(span<132. || wall){
			Land land=land_at(p);
			if(wall)h+=ledges(p,bedded(land),mesh);
			if(span<132.){
				vec2 rise=ground_lift(p,land,span);
				h+=rise.x;
				// A slip face lies loose all through. As TerrainField.Slip.
				loose_layer=mix(rise.y,1.,(land.soft.x+.15*land.hard.w)*(1.-.8*land.wear)*smoothstep(.48,.61,length(slope)));
				loose_layer=mix(loose_layer,.5,smoothstep(92.,132.,span));
				if(span<62.){
					// Stones and grass ask for the same lumps by the survey's slope.
					relief_cover=lump_cover(p,land,slope);
					// A continuous tangent at each grid point. Large quads must not
					// leave triangle-shaped facets in raking light. A shadow needs none.
					vec2 r=vec2(max(clamp(span*.011,.03,.4),.55*mesh),0.);
					if(!caster)slope+=vec2(ground_lift(p-r.xy,land,span).x-rise.x,
						ground_lift(p-r.yx,land,span).x-rise.x)*((1.-smoothstep(32.,62.,span))/r.x);
					float clean=span<38.?(1.-smoothstep(.001,.017,abs(groove)))*(1.-pressure_at(p)):0.;
					h+=lump_lift(p,relief_cover*clean,broken(land,groove,0.),span,caster?2.*mesh:mesh);
				}
			}
		}
		// A coarse shadow triangle bridges small troughs. Recess only the
		// sand caster, increasing clearance with the sampling footprint.
		if(caster){
			float reach=96.*mesh;
			h-=.008+.042*smoothstep(1.,13.,reach)+.09*smoothstep(13.,65.,reach);
			// Its triangles are twice as wide and would stand out of a sheer face as black wedges.
			h-=.6*pitch*max(0.,length(slope)-1.1);
		}
		VERTEX=wp=vec3(p.x,h-sunk,p.y);
		VERTEX.y+=shimmer(p,span);
		if(!caster){
			cloud=shade_at(vec3(p.x,survey_high+groove,p.y));
			ambient_cut=contact_occlusion(wp);
		}
		NORMAL=unit(vec3(slope.x,1.,slope.y),vec3(0.,1.,0.));
	}
	// Infinitely far behind the picture a point takes all of its triangles along.
	POSITION=gone?vec4(0.,0.,-1e8,0.):PROJECTION_MATRIX*(VIEW_MATRIX*vec4(VERTEX,1.));
}

// Lean a unit normal by a slope measured along the surface it belongs to.
vec3 leaned(vec3 n,vec2 slope){
	vec3 t=vec3(n.y,-n.x,0.)*inversesqrt(max(.0001,n.x*n.x+n.y*n.y));
	vec3 b=vec3(0.,-n.z,n.y)*inversesqrt(max(.0001,n.y*n.y+n.z*n.z));
	return unit(n+t*slope.x+b*slope.y,n);
}
// The state of the ground at one pixel, gathered material by material.
struct Look {
	vec3 colour;
	vec3 slope;    // Leans the normal in the world.
	float shade;
	float rough;
	float dark;    // What water makes of the colour.
};
void add_skin(inout Look look,float w,vec3 colour,vec3 slope,float shaded,float rough,float dark){
	look.colour+=w*colour;
	look.slope+=w*slope;
	look.shade+=w*shaded;
	look.rough+=w*rough;
	look.dark+=w*dark;
}

// Clay and packed beach shine when they are wet. Loose dunes only darken.
float polished(vec4 soft,vec4 hard,float soak,float glaze,float contact){
	return clamp(.83*glaze+soak*(dot(soft,vec4(.20,0.,.42,.62))+dot(hard,vec4(.45,.35,.4,.25))+.39*contact*(soft.x+soft.w)),0.,1.);
}
// How much of a grain of this size, in metres, a pixel can still show. Every kind
// fades by its own size over a long way, never all of them at one distance.
float seen(float grain_size,float pixel){return 1.-smoothstep(.2*grain_size,.8*grain_size,pixel);}

void fragment(){
#ifdef CUT
	// Holes.cs defines this near a tunnel.
	if(hole_at(wp.xz)<0.)discard;
#endif
	vec2 p=wp.xz;
	vec2 q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	shade.x=smoothstep(48.,97.,dist);
	vec2 dx=dFdx(local_ground), dy=dFdy(local_ground);
	vec2 vertical=vec2(dFdx(wp.y),dFdy(wp.y));
	vec2 wx=vec2(dot(dx,across),dot(dx,downwind));
	vec2 wy=vec2(dot(dy,across),dot(dy,downwind));
	// The longest axis of the projected pixel also includes wall height.
	// A diagonal grazing view can span more than either screen derivative.
	float xx=dot(dx,dx)+vertical.x*vertical.x;
	float yy=dot(dy,dy)+vertical.y*vertical.y;
	float xy=dot(dx,dy)+vertical.x*vertical.y;
	float footprint=pixel_filter*sqrt(max(0.,.5*(xx+yy+sqrt(max(0.,(xx-yy)*(xx-yy)+4.*xy*xy)))));
	// An area estimate alone resolves impossible detail on grazing slopes.
	float texel=mix(sqrt(abs(dx.x*dy.y-dx.y*dy.x)),footprint,.42);
	float coarse=1.-smoothstep(.012,.069,mix(texel,footprint,.72));
	// The width of a pixel for the grains. It leans to the long side, so that no
	// one-pixel flecks get into the spatial upscaler at grazing angles.
	float pixel=mix(texel,footprint,.68);
	// What the survey says about this pixel.
	vec2 sx=dx/8192.,sy=dy/8192.;
	vec2 at=coarse_uv(p);
	vec4 paint=textureGrad(island_tint,at,sx,sy);
	Land land=Land(textureGrad(island_cover,at,sx,sy),textureGrad(island_rock,at,sx,sy),paint.a);
	vec3 state=textureLod(island_state,at,0.).rgb;
	vec4 lie;
	vec3 close_at=sheet_uv(p);
	float dug=0.;
	if(close_at.z>0.){
		vec2 tx=dx/sheet_size(),ty=dy/sheet_size();
		vec4 laid=textureGrad(sheet_tint,close_at.xy,tx,ty);
		dug=laid.a;
		paint.rgb=mix(paint.rgb,laid.rgb,dug);
		lie=textureGrad(sheet_grade,close_at.xy,tx,ty);
	}else lie=textureGrad(island_grade,fine_uv(p),sx,sy);
	float bend=lie.b*2.-1.;
	vec3 drifted=carried_uv(p);
	if(drifted.z>0.){
		// Storms shape this part anew, so its slopes come from the heights. Under the decks it is dark.
		vec2 l=lie.rg*2.-1.;
		l=l*inversesqrt(max(.01,1.-dot(l,l)))+carried_lean(p,max(.5,footprint));
		lie.rg=unit(vec3(l,1.),vec3(0.,0.,1.)).xy*.5+.5;
		lie.a*=textureLod(carried_map,drifted.xy,0.).a;
	}
	// The mesh only holds the grade between its own vertices. Past the reach of
	// tracks and banks, light the surveyed bed at the pixel instead.
	float survey=smoothstep(34.,96.,dist);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	if(survey>0.){
		vec2 l=lie.rg*2.-1.;
		up=unit(mix(up,vec3(l.x,sqrt(max(.01,1.-dot(l,l))),l.y),survey),vec3(0.,1.,0.));
	}
	// Walls of stone, cut ones and grown ones. The ground is made of half metres and folds a slanting
	// wall into pleats, so light the wall as a whole, the way it stands over a few metres.
	float hewn_part=0.,grown_part=0.;
	vec2 wallward=vec2(1.,0.);
	if(close_at.z>0.){
		vec3 plane=cross(vec3(dy.x,vertical.y,dy.y),vec3(dx.x,vertical.x,dx.y));
		plane*=sign(plane.y)/max(1e-9,length(plane));
		// Far off the picture of the slopes is too coarse for a face, close by the mesh has corners.
		vec2 l=lie.rg*2.-1.;
		// A step of the mesh that the picture misses is still too steep for soil.
		float mapped=length(l)/sqrt(max(.01,1.-dot(l,l))),meshed=length(plane.xz)/max(.05,plane.y);
		float sheer=smoothstep(1.15,1.6,max(mix(mapped,meshed,smoothstep(14.,40.,dist)),.7*meshed));
		// Triangle by triangle the foot and the edge of a face would be rows of teeth. So a level line
		// parts it from what lies below and above, frayed by rubble.
		vec4 face=texelFetch(sheet_brink,ivec2(close_at.xy*2.*sheet_size()),0);
		if(face.a>.5 && face.g>0.){
			float turn=(face.b-.5)*TAU,thick=face.g*255./16.;
			vec2 rise=vec2(cos(turn),sin(turn));
			float behind=(face.r*255.-128.)/16.+.5*dot(fract(close_at.xy*2.*sheet_size())-.5,rise);
			float toe=bed(p-(behind+thick+.7)*rise),crest=bed(p-(behind-.7)*rise);
			float body=smoothstep(.06,.3,wp.y-toe-.5*bed_noise(p*1.9)-.25*bed_noise(p*6.1))*smoothstep(.02,.2,crest-wp.y);
			sheer=mix(sheer,body,smoothstep(1.,1.8,crest-toe)*step(-thick-2.5,behind)*step(behind,1.5));
		}
		hewn_part=smoothstep(.45,.8,dug)*sheer;
		if(sheer>0.){
			wallward=textureLod(sheet_grade,close_at.xy,4.).rg*2.-1.;
			wallward=unit(wallward,vec2(1.,0.));
			// The picture of the materials is coarser than a wall is thick. What lies at its foot
			// or on its edge does not cover it, so ask for the rock on either side.
			float rock_part=land.hard.x;
			if(rock_part<.35)rock_part=max(rock_part,max(textureLod(island_rock,coarse_uv(p-3.5*wallward),0.).x,textureLod(island_rock,coarse_uv(p+3.5*wallward),0.).x));
			grown_part=smoothstep(.1,.35,rock_part)*(sheer-hewn_part);
		}
		up=unit(mix(up,unit(vec3(3.*wallward.x,1.,3.*wallward.y),up),hewn_part+grown_part),up);
	}
	float steep=length(up.xz)/max(.05,up.y);
	// The skyline is a four-metre picture. Close by the shadow map draws the
	// edge of a crest, so there the skyline only fills what lies far below it.
	shade.w=smoothstep(mix(-.12,-.022,shade.x),mix(-.03,.026,shade.x),sun_clearance(p,0.));

	// Tracks. Read the slope of a sand bank across two cells. Single cells are
	// heaps of grains that a real bank would not hold.
	vec2 slope=vec2(0.);
	float cut=groove;
	float compact=0.;
	vec2 floor_state=vec2(0.);
	float lip=0.;
	float weight=coverage(p);
	float clod=crumble(land);
	if(touched(p)){
		float reach=mix(1.55,.74,clod);
		vec2 d=vec2(cell_pitch*mix(2.1,reach,weight),0.);
		vec4 edge=vec4(offset(p-d.xy),offset(p+d.xy),offset(p-d.yx),offset(p+d.yx));
		slope=(edge.xz-edge.yw)/(2.*d.x);
		cut=offset(p);
		if(weight>0.){
			vec3 uvw=patch_uv(p);
			if(uvw.z>=0.){
				compact=textureLod(density_grid,uvw,0.).r*weight;
				floor_state=textureLod(substrate_grid,uvw,0.).rg*weight;
			}
		}
		lip=clamp((dot(edge,vec4(.25))-cut)*mix(18.,20./(reach*reach),weight),-.68,1.);
	}
	float clean=(1.-smoothstep(.001,.021,abs(cut)))*(1.-compact);
	float wall_grade=length(slope);
	Lumps lump=Lumps(0.,vec2(0.),1.,0.);
	shade.z=0.;
	float carved=1.-smoothstep(60.,180.,dist);
	if(carved>0.){
		vec2 cover=carved*max(relief_cover*clean,vec2(0.,broken(land,cut,wall_grade)));
		lump=lumps_at(p,cover,dx,dy,1.+.07*dist);
		slope-=lump.grade;
		if(dist<100.)shade.z=lump_shadow(p,cover,lump.high,key_ray,.7*texel)*(1.-smoothstep(40.,100.,dist));
	}
	float trench=smoothstep(.002,mix(.032,.051,weight),-cut);
	float bank=smoothstep(.002,.037,cut);
	// Match SandSimulation.Material. The colour and sheen of a buried floor
	// disappear behind new loose fill even in a deep cut.
	float wet=0.,firm=0.,fill=0.;
	float contact=compact;
	if(weight>0. && (abs(cut)>.0001 || floor_state.x>.0001)){
		vec2 t=p*(TAU/16384.);
		float seam=sin(243.*t.x+119.*t.y+1.47*sin(58.*t.y-77.*t.x));
		float basin=cos(51.*t.x-108.*t.y+1.61*seam);
		float cap=.054+.16*loose_layer+.034*seam;
		fill=smoothstep(.012,.079,max(0.,cut+floor_state.r));
		firm=smoothstep(.50*cap,1.53*cap,-cut)*(1.-fill);
		wet=(.16+.78*smoothstep(-.68,.93,basin))*(.06+.94*smoothstep(.72*cap,cap+.30,-cut));
		wet*=(1.-.76*fill)*smoothstep(.002,.023,-cut)*(land.soft.x+land.soft.y+land.soft.z);
		contact=max(compact,(1.-fill)*firm*floor_state.g);
	}
	// Sample the surrounding bank over a wider footprint than the normal.
	// A piled shoulder cuts off more of the sky seen from the rut floor.
	float cavity=0.;
	float rim_light=0.;
	if(weight>0. && abs(cut)>.002 && coarse>0.){
		vec2 r=vec2(cell_pitch*3.6,0.);
		vec4 bank_h=vec4(offset(p-r.xy),offset(p+r.xy),offset(p-r.yx),offset(p+r.yx));
		float mean=dot(clamp((bank_h-vec4(cut))/.14,-1.,1.),vec4(.25));
		cavity=coarse*max(0.,mean);
		rim_light=coarse*max(0.,-mean);
	}
	// Hummocks keep their edges after the mesh gets too coarse for them.
	float roots=dot(land.soft,vec4(0.,.42,1.,.3))*(1.-.7*land.wear);
	if(roots>.01 && dist>30. && dist<150.)
		slope-=roots*hummocks(p,log2(max(1.,mix(texel,footprint,.26)*32.))).yz*smoothstep(30.,62.,dist)*(1.-smoothstep(70.,150.,dist));

	// Only wide, irregular mineral deposits survive in the far field.
	Deposits d=deposits(p,q);
	float wash=d.wash,iron=d.iron,mantle=d.mantle,mineral=d.mineral,fleck=d.fleck;

	// The relief of open ground and of rock at every distance, in wind space.
	const mat2 WIND=mat2(across,downwind);
	Drift open=open_relief(drift_map,q,wx,wy,dist,vec3(17.,79.,367.),WIND,.5,-1.);
	// Wind has not drawn on ground that was dug and tipped.
	float drawn=1.-.88*dug;
	open=Drift(open.shade*drawn,open.lean*drawn,open.shut*drawn);
	Drift rock=Drift(0.,vec3(0.),0.);
	if(land.hard.x+land.hard.y+land.hard.z>.004)
		rock=open_relief(crag_map,q,wx,wy,dist,vec3(23.,97.,431.),WIND,.42,1.);

	// Sort the materials. Fray the wide borders of the survey, then let the
	// stronger share win, so grass ends in tufts and rock breaks through sand.
	// One that is not there must stay out of it: where it won, nothing covered the ground.
	float fray=.5*(mineral-.5)+.45*(fleck-.5)+1.5*open.shade+.45*coarse*(bed_noise(p*3.7+fleck)-.5);
	float speck=.4*(mantle-.5)-1.3*open.shade+1.4*rock.shade+.6*coarse*(bed_noise(p*2.3+31.)-.5);
	vec4 soft=mix(vec4(-9.),land.soft+4.*land.soft*(1.-land.soft)*vec4(fray,speck,-speck,-fray),step(.004,land.soft));
	vec4 hard=mix(vec4(-9.),land.hard+4.*land.hard*(1.-land.hard)*vec4(speck,fray,-fray,-speck),step(.004,land.hard));
	float top=max(max(max(soft.x,soft.y),max(soft.z,soft.w)),max(max(hard.x,hard.y),max(hard.z,hard.w)))-mix(.16,.5,smoothstep(.02,2.,texel));
	soft=max(vec4(0.),soft-top);
	hard=max(vec4(0.),hard-top);
	float whole=1./max(.0001,dot(soft+hard,vec4(1.)));
	whole*=1.-hewn_part-grown_part;
	soft*=whole;
	hard*=whole;
	// The survey's own colour, divided among the materials it was mixed from.
	vec3 earth=linear_light(paint.rgb);
	vec3 mixed=vec3(0.);
	for(int i=0;i<4;i++)mixed+=land.soft[i]*PIGMENT[i]+land.hard[i]*PIGMENT[i+4];
	mixed=max(vec3(.01),mixed);
	#define EARTH(k) (earth*mix(vec3(1.),PIGMENT[k]/mixed,.72))

	// A worn track: two lines that the wheels have pressed, a crown between them that
	// keeps its cover, and loose grit pushed out to the sides.
	vec2 track=vec2(0.);
	float worn=0.;
	if(land.wear>.02 && texel<1.5){
		track=ruts(p,1.2*texel);
		worn=smoothstep(.03,.42,land.wear*(.8+.7*mineral))*(1.-smoothstep(.5,1.5,texel));
	}
	float line=worn*track.y*(1.+.5*(fleck-.5))*(1.-.6*(land.hard.x+land.hard.y));

	// Rain soaks all open ground. What stands out dries first, ruts and hollows last. Where traffic
	// has worn off what grows there, the bare earth turns to mud that covers the rest, and on level
	// ground water stands in the ruts and the hollows. As Water.At and Mixture in the simulation.
	// The ground only knows that while rain or wet ground is within 2 km of the eye, see GroundMesh.Kind.
#ifdef WET
	#define RAINY(line) line
	float rained=0.,rain=0.,film=0.,bare=0.,deep=-1.;
	// Sand dries in 300 seconds, turf in 360, litter in 400 and clay in 420, sandstone in 140, lava in 180,
	// gravel in 260 and salt in 170.
	float kept=dot(rain_kept(p),vec4(dot(land.hard,vec4(1.,.33,0.,.5)),dot(land.hard,vec4(0.,.67,.4,.5)),
		dot(land.soft,vec4(1.,.5,.17,0.))+.6*land.hard.z,dot(land.soft,vec4(0.,.5,.83,1.))));
	kept*=kept*(1.-smoothstep(1300.,2000.,dist));
	if(kept>0.){
		float low=1.6*trench-1.2*bank-2.5*bend+2.4*(mantle-.5)+1.4*(mineral-.5)+.9*(fleck-.5)-3.*max(0.,lump.high);
		rain=rain_wets(kept);
		rained=rain_wets(kept*exp2(clamp(low,-2.5,2.5)));
		film=1.-exp(-.05*rain_rate(p));
		bare=land.wear*smoothstep(0.,.3,dot(land.soft,vec4(0.,.3,.6,1.))+dot(land.hard,vec4(0.,0.,.3,.05)));
		float mud=smoothstep(.25,.7,bare*rained*(1.+.7*(fleck-.5)+.5*(mantle-.5)));
		soft.w+=mud*(soft.y+soft.z+hard.z);
		soft.yz*=1.-mud;
		hard.z*=1.-mud;
		float full=rain*mix(dot(land.soft,vec4(0.,.35,.35,1.))+dot(land.hard,vec4(.4,.8,1.5,.4)),1.,bare);
		if(full>.01){
			float hollow=.55*bed_noise(.23*p)+.28*bed_noise(.61*p+17.)+.17*bed_noise(1.7*p+31.);
			vec2 l=lie.rg*2.-1.;
			deep=max(.08-cut-.11/min(1.,full),.16*(hollow-1.+.38*full))-.9*max(0.,length(l)/sqrt(max(.01,1.-dot(l,l)))-.05);
		}
	}
#else
	#define RAINY(line)
#endif

	// Loose grains shake off the rock and gather between the stones.
	const float DRY=.87;
	float close=1.-smoothstep(90.,240.,dist);
	float grain_tint=1.;
	float sparkle=0.;
	vec2 bump=vec2(0.);
	Look look=Look(vec3(0.),vec3(0.),0.,0.,0.);

	if(soft.x>.004){
		// Deposits of other sand, wide and pale. All that has an edge is in the tiles.
		float lightness=.394+(wash-.5)*.17+(iron-.5)*.12+(mantle-.5)*.07*(1.-smoothstep(2.,12.,footprint));
		// Pale quartz is sorted onto the brinks. The iron-rich grains stay low.
		lightness=clamp(lightness+.20*bend,0.,1.);
		// Black sand has no iron to stain it. The same clouds would look like smears.
		lightness=mix(.394,lightness,mix(.3,1.,smoothstep(.03,.24,earth.g)));
		vec3 sand=mix(vec3(.316,.146,.056),vec3(.798,.551,.303),lightness)/vec3(.506,.306,.153);
		sand=EARTH(0)*pow(max(sand,vec3(0.)),vec3(.85));
		float basin=smoothstep(-.14,.73,-bend+.43*(iron-.54));
		sand*=mix(vec3(1.),vec3(.80,.74,.69),basin*.55);
		// The slip face: sand that slid down a moment ago. It is finer, still a
		// little damp, and lies in tongues down the slope.
		float lee=smoothstep(.40,.56,steep);
		Drift drift=Drift(.52*open.shade,.17*open.lean,.8*open.shut);
		if(lee>0.){
			Drift slid=face_relief(slide_map,wp,dx,dy,vertical,up,dist,vec2(19.,83.),1.92,.5,-1.);
			drift=Drift(mix(drift.shade,.34*slid.shade,lee),mix(drift.lean,.36*slid.lean,lee),mix(drift.shut,.7*slid.shut,lee));
			sand*=1.-lee*vec3(.05,.08,.10);
		}
		// A track wipes them out.
		float still=clean*(1.-.8*land.wear);
		sand*=vec3(1.)+vec3(.30,.36,.44)*drift.shade*still;
		sand*=1.+max(0.,bend)*(1.-lee)*vec3(.045,.075,.090);
		// Wind sorts the grains: pale and fine on a crest, dark and coarse in a hollow.
		sand*=vec3(1.)+vec3(1.1,1.35,1.6)*clamp(lump.high,-.10,.05)*(1.-contact);
		float shaded=0.;
		// Its mips average the packed grit. This limit only saves the reads.
		float packed_grit=seen(.045,pixel);
		if(!economy && packed_grit>0.){
			vec3 scatter=minerals(q*1.817,wx*2.52,wy*2.52);
			float quartz=packed_grit*(1.-.65*wet)*(1.-.54*contact);
			grain_tint+=quartz*(scatter.z*1.22-.122*smoothstep(.025,.153,-scatter.z));
			bump+=quartz*(across*scatter.x-downwind*scatter.y)*.59;
		}
		if(coarse>0.){
			// Small clumps, sub-pebble grains and the occasional sun glint.
			float clump=noise(q*vec2(16.,22.))-.5;
			vec2 grit=vec2(seen(1./64.,pixel),seen(1./114.,pixel));
			if(grit.x>0.)grit.x*=noise(q*64.)-.5;
			if(grit.y>0.)grit.y*=noise(q*114.+vec2(3.,7.))-.5;
			// The pressure map burnishes the bottom of the rut even after
			// wind has softened its profile.
			float free=clamp(1.-contact*.73+.28*bank-.29*wet+.2*fill,0.,1.28);
			bump+=(coarse*vec2(clump,-clump)*.053+grit*.156)*free;
			grain_tint+=coarse*clump*.055+grit.x*.131+grit.y*.108;
			// Sparse mineral fragments at millimetre scale, fixed to the ground.
			float small=seen(1./246.,pixel);
			if(small>0.){
				vec2 sub=q*246.+grit*1.7;
				float dark=grain(floor(sub));
				vec2 seed=vec2(dark,grain(floor(sub)+191.));
				float dot_mask=1.-smoothstep(.041,.39,length(fract(sub)-.5+.31*(seed-.5)));
				grain_tint+=small*dot_mask*(smoothstep(.69,1.,dark)*.24-smoothstep(.82,1.,1.-dark)*.37);
			}
			sparkle=soft.x*(1.-wet)*free*smoothstep(.345,.5,grit.y)*smoothstep(.16,.31,grit.x);
		}
		const float skin_end=90.;
		if(!economy && dist<skin_end && texel<.065){
			float fresnel=(1.-smoothstep(12.,skin_end,dist))*(1.-smoothstep(.012,.064,texel));
			float skin=clamp(.31+.69*clean+.62*bank-.31*compact,0.,1.)*fresnel;
			vec2 sun_uv=vec2(dot(across,key_ray.xz),dot(downwind,key_ray.xz));
			sun_uv/=max(.001,length(sun_uv));
			SandLight grains=grains_light(q,wx*1.42,wy*1.42,sun_uv,log2(max(1.,texel*1290.)));
			sand*=max(vec3(.52),vec3(1.)+.5*skin*grains.tint);
			// Dry sand scatters light into its own pits. Shade them lightly.
			shaded=skin*clamp((grains.shade-.14*abs(key_ray.y))*.45,.0,.09);
			grain_tint*=1.-skin*clamp(grains.pit*.7,-.12,.3)*.25-.47*shaded;
			bump*=1.-.24*skin;
			bump+=(across*grains.slope.x+downwind*grains.slope.y)*skin*.27;
		}
		grain_tint=mix(1.,grain_tint,soft.x);
		bump*=soft.x;
		add_skin(look,soft.x,sand,drift.lean*still,shaded+drift.shut*still,DRY,.48);
	}
	if(soft.y>.004){
		Skin s=close>0.?soft_skin(p,4.,2.,dx,dy,bed_noise(p*.43+mantle*2.)):PLAIN;
		// Bare soil shows where a tire has torn the sward.
		float torn=max(contact,smoothstep(.004,.05,abs(cut)));
		vec3 green=EARTH(1)*(1.+.25*(fleck-.5)+.25*(mantle-.5)+.6*open.shade);
		green=mix(green,vec3(.225,.150,.076)*(1.+.5*open.shade),min(1.,1.1*line));
		green=mix(green,vec3(.098,.066,.038),.85*torn);
		add_skin(look,soft.y,green*mix(vec3(1.),s.tint*(1.-.44*s.shade),close),
			vec3(s.slope.x,0.,s.slope.y)*close+.55*open.lean,s.shade*close+1.3*open.shut,.88,.66);
	}
	if(soft.z>.004){
		Skin s=close>0.?soft_skin(p+.056*vec2(mineral,fleck),2.,1.26,dx,dy,mineral):PLAIN;
		// From afar the survey shows the crowns. Close up it is their floor: leaves that the wind has
		// heaped up, dark humus between them and moss where it stays damp.
		float heap=bed_noise(p*.31+1.7*mantle)+.5*(fleck-.5);
		vec3 peat=mix(vec3(.086,.056,.034),vec3(.185,.112,.050),smoothstep(.30,.62,heap));
		peat=mix(peat,vec3(.085,.100,.034),.8*smoothstep(.50,.72,mantle+.5*open.shade+.35*(mineral-heap)));
		peat*=1.+.25*(fleck-.5)+.8*open.shade;
		peat=mix(peat,EARTH(2)*(1.+1.1*open.shade),smoothstep(50.,160.,dist)*state.b);
		add_skin(look,soft.z,peat*mix(vec3(1.),s.tint*(1.-.44*s.shade),close),
			vec3(s.slope.x,0.,s.slope.y)*close+.6*open.lean,s.shade*close+1.3*open.shut,.88,.58);
	}
	if(soft.w>.004){
		Skin s=close>0.?soft_skin(p+.043*vec2(mantle,fleck),0.,1.3,dx,dy,fleck):PLAIN;
		vec3 silt=EARTH(3)*(1.+.25*(fleck-.5)+.2*(mineral-.5)+.8*open.shade);
		// Tires comb it along the way: shallow lines that wander, meet and part.
		vec3 comb=vec3(0.);
		float lines=smoothstep(.05,.35,land.wear)*seen(.5,pixel);
		if(lines>0.){
			vec2 drawn_out=p*vec2(.103,-.079);
			vec2 e=vec2(.25,0.);
			float away=track_line(p);
			vec2 side=4.*(vec2(track_line(p+e.xy),track_line(p+e.yx))-away);
			away+=1.1*(bed_noise(p*.137)-.5)+.34*(bed_noise(p*.47+9.)-.5);
			float here=bed_noise(drawn_out+vec2(2.7*away,0.))+.5*bed_noise(2.3*drawn_out+vec2(6.7*away,40.));
			float next=bed_noise(drawn_out+vec2(2.7*away+.19,0.))+.5*bed_noise(2.3*drawn_out+vec2(6.7*away+.47,40.));
			comb=lines*(.25+.75*smoothstep(.3,.7,bed_noise(p*.21+vec2(5.,mineral))))*vec3(side*(here-next)*1.1,here-.75);
		}
		add_skin(look,soft.w,silt*mix(vec3(1.),s.tint*(1.-.44*s.shade),close)*(1.+.55*comb.z),
			vec3(s.slope.x,0.,s.slope.y)*close+vec3(comb.x,0.,comb.y)+.3*open.lean,s.shade*close+open.shut,.80,.55);
	}
	vec3 px=vec3(dx.x,vertical.x,dx.y),py=vec3(dy.x,vertical.y,dy.y);
	if(hard.x>.004){
		// Broken blocks on the flat. Where it stands up, ribs and jointed faces run
		// down the slope, and the edges of old flows across it.
		float wall=smoothstep(.46,.82,steep+.3*(fleck-.5)+.5*rock.shade);
		vec3 basalt=EARTH(4)*(1.35+.5*(bed_noise(p*.314+.46*vec2(mantle,mineral))-.5)+.4*(mineral-.5));
		vec3 lean=vec3(0.);
		vec3 tint=vec3(1.);
		float shaded=0.,rough=.86;
		if(wall<.99){
			tint+=3.6*rock.shade;
			lean=1.5*rock.lean;
			shaded=.62*rock.shut;
			if(close>0.){
				Skin s=stone_skin(p,SCREE,dx,dy);
				tint*=mix(vec3(1.),s.tint*(1.-s.shade),close);
				lean+=vec3(s.slope.x,0.,s.slope.y)*close;
				shaded+=s.shade*close;
				rough=mix(.86,s.rough,.5*close);
			}
		}
		if(wall>.01){
			Drift face=face_relief(crag_map,wp,dx,dy,vertical,up,dist,vec2(17.,83.),1.5,.42,1.);
			vec3 bare=vec3(1.4+5.*face.shade);
			vec3 stand=2.2*face.lean;
			float deep=.95*face.shut;
			// Two metres of scan turn to blotches where a pixel holds a hand of them.
			float skin_part=1.-smoothstep(.018,.055,texel);
			if(skin_part>0.){
				Outcrop skin=cliff_surface(wp,up,px,py,mantle,mineral,estuary_map,estuary_map,vec3(10.,11.,2.));
				bare*=mix(vec3(1.),clamp(skin.tint,vec3(.3),vec3(1.45)),skin_part);
				stand+=skin.slope*skin_part;
				deep+=skin.occlusion*skin_part;
			}
			tint=mix(tint,bare,wall);
			lean=mix(lean,stand,wall);
			shaded=mix(shaded,min(.85,deep),wall);
		}
		add_skin(look,hard.x,basalt*max(vec3(.2),tint),lean,shaded,rough,.45);
	}
	if(hewn_part+grown_part>.004){
		float over=bed(p-1.7*wallward)-wp.y,under=wp.y-bed(p+1.7*wallward);
		Hewn cut_stone;
		if(hewn_part>grown_part)cut_stone=hewn(wp,wallward,over,under,pixel);
		else cut_stone=columns(wp,wallward,over,under,earth,state.r,pixel);
		Drift face=face_relief(crag_map,wp,dx,dy,vertical,up,dist,vec2(17.,83.),1.5,.42,1.);
		cut_stone.colour*=1.+2.*face.shade;
		cut_stone.slope+=.9*face.lean;
		cut_stone.shade+=.4*face.shut;
		float skin_part=1.-smoothstep(.018,.055,texel);
		if(skin_part>0.){
			Outcrop skin=cliff_surface(wp,up,px,py,.5,.5,estuary_map,estuary_map,vec3(10.,11.,2.));
			cut_stone.colour*=mix(vec3(1.),clamp(skin.tint,vec3(.4),vec3(1.45)),skin_part);
			cut_stone.slope+=.8*skin.slope*skin_part;
			cut_stone.shade+=.7*skin.occlusion*skin_part;
		}
		add_skin(look,hewn_part+grown_part,cut_stone.colour,cut_stone.slope,min(.85,cut_stone.shade),mix(.86,.5,grown_part*smoothstep(.6,.95,state.r)),.45);
	}
	if(hard.y>.004){
		// Decks are worn dunes that turned to stone.
		vec3 facies=EARTH(5);
		float wall=smoothstep(.38,.70,steep+.2*(fleck-.5));
		vec3 tint=vec3(1.),lean=vec3(0.);
		float shaded=0.;
		if(wall<.99){
			Slickrock deck=slickrock(wp,up,px,py);
			tint=deck.colour/vec3(.520,.262,.150)*(1.+1.5*rock.shade);
			lean=deck.slope+.6*rock.lean;
			shaded=deck.shade+.35*rock.shut;
		}
		if(wall>.01){
			Slickrock face=sandstone_wall(wp,up,px,py,texel,footprint,mantle,mineral);
			tint=mix(tint,face.colour,wall);
			lean=mix(lean,face.slope,wall);
			shaded=mix(shaded,face.shade,wall);
		}
		add_skin(look,hard.y,facies*tint,lean*clean,shaded*clean,.88,.62);
	}
	if(hard.z>.004){
		float brine=smoothstep(.23,.9,noise(d.stone*.73+3.*mineral)*.5+mantle*.6);
		vec3 pale=EARTH(6)*mix(vec3(.80,.72,.62),vec3(1.10,1.12,1.14),brine);
		// Plates of crust, with dust in the seams between them.
		pale*=1.+.35*open.shade-vec3(.20,.27,.36)*rock.shut;
		vec3 lean=.25*rock.lean+.15*open.lean;
		float shaded=.15*rock.shut;
		// Wider plates, a stride across, hold the pan together from further off.
		float broad=1.-smoothstep(.10,.36,texel);
		if(broad>0.){
			Skin s=stone_skin(p*.19+43.,CRUST,dx*.19,dy*.19);
			pale*=1.-broad*vec3(.40,.50,.60)*s.shade;
			lean+=.6*broad*vec3(s.slope.x,0.,s.slope.y);
		}
		if(close>0.){
			Skin s=stone_skin(p,CRUST,dx,dy);
			// Thin chalky tops, with warm dust in the open fissures.
			vec3 crust=mix(s.tint,vec3(dot(s.tint,vec3(.24,.62,.14))),.68)*mix(vec3(.86,.72,.54),vec3(1.06,1.09,1.12),smoothstep(.14,.68,s.high));
			pale*=mix(vec3(1.),crust*(1.-.7*s.shade),close);
			lean+=vec3(s.slope.x,0.,s.slope.y)*close;
			shaded+=s.shade*close;
		}
		add_skin(look,hard.z,pale*(1.-.2*contact),lean,shaded,.84,.72);
	}
	if(hard.w>.004){
		vec3 chip=EARTH(7)*(1.+.3*(mineral-.5)+.2*(fleck-.5)+1.2*open.shade);
		vec3 lean=.8*open.lean;
		float shaded=1.3*open.shut,rough=.87;
		if(close>0.){
			Skin s=stone_skin(p,GRAVEL,dx,dy);
			float press=1.-.47*max(contact,land.wear);
			chip*=mix(vec3(1.),max(vec3(.13),vec3(1.)+(s.tint-1.)*press)*(1.-s.shade),close);
			lean+=vec3(s.slope.x,0.,s.slope.y)*(close*press);
			shaded+=s.shade*close;
			rough=mix(rough,s.rough,.5*close);
		}
		add_skin(look,hard.w,chip,lean,shaded,rough,.6);
	}
	// Traffic presses the ground smooth and works dust into it.
	if(worn>0.){
		vec3 dust=mix(earth,vec3(dot(earth,vec3(.3,.6,.1))),.25);
		look.colour=mix(look.colour,look.colour*.72+.10*dust,.85*line);
		look.colour*=1.+worn*.35*max(0.,track.x);
		look.slope*=1.-.6*line;
	}
	float occluded=look.shade;

	// Almost-vertical bank walls have very little XZ area. Project material in
	// two other planes so these grains are not stretched into stripes.
	float loose_soil=1.-hard.x-hard.y;
	// Mud has crumbs of its own, further down.
	float disturbed=smoothstep(.001,.026,abs(cut))*coarse*loose_soil*(1.-smoothstep(.3,.8,soft.w));
	if(disturbed>.001){
		float wall=smoothstep(.23,1.13,length(slope));
		vec2 s=abs(slope)+.001;
		float pebbles=mix(noise(wp.xy*vec2(38.,29.)),noise(wp.zy*41.),s.x/(s.x+s.y));
		float fragments=noise(q*31.+pebbles*.78);
		float scatter=mix(fragments,pebbles,wall);
		float free=min(1.,fill+.78*bank+.41*wall);
		// Faces break into chips at two scales. Their hard lit edges sit above a
		// more porous, rough shoulder, with a finer pressed floor.
		vec2 flake=(vec2(noise(wp.xy*48.+pebbles),noise(wp.zy*59.+fragments))-.5)*seen(1./53.,pixel);
		float broken=clamp(1.17*bank+.64*wall+.53*fill,0.,1.);
		bump+=(vec2(fragments,pebbles)-.5)*disturbed*(.119+.43*free)*clod;
		bump+=disturbed*flake*(.085+.31*broken)*clod;
		grain_tint+=broken*disturbed*(flake.x+flake.y)*.23;
		grain_tint+=clod*disturbed*((scatter-.5)*.25+.133*free*(smoothstep(.44,.82,scatter)*(1.-.44*wet)-.46));
	}

	// Water. The ground is wet up to where the sea stood lately, and around
	// lakes and streams. It darkens first, then takes a sheen.
	float damp=state.r,over=64.,run=64.;
	if(wp.y<4.5 || damp>.02){
		float pool=standing(p);
		float inland=inland_at(p);
		float level=pool>-60.?pool:-64.;
		if(inland<400. && wp.y<4.5){
			level=max(level,tide_mark(surf_seconds));
			// The last high run leaves a sheen above the returning sheet.
			if(inland<64. && wp.y<3.)run=wp.y-sea_at(p,wp.y-cut,shore_at(p),surf_seconds,0.).level;
		}
		over=wp.y-level;
	}
	float level_ground=1.-smoothstep(.14,.48,steep);
	float glaze=(1.-smoothstep(.003,.30,run-.09*(fleck-.5)))*level_ground;
	float wetted=max(damp,1.-smoothstep(.12,.85,over+.22*(fleck-.5)+.16*(mineral-.5)));
	RAINY(wetted+=.9*rained*(1.-wetted);)
	float soak=smoothstep(.12,.92,wetted+1.4*(mantle-.5)*wetted*(1.-wetted));
	// While it pours, a film of water shines on what does not swallow it.
	RAINY(glaze=max(glaze,film*level_ground*(dot(soft,vec4(0.,.06,.05,.45))+dot(hard,vec4(.32,.42,.5,.14))));)
	// The pass that feeds contact shading needs a roughness as well. Without the ragged edges
	// and the sorting of the materials it costs that pass next to nothing.
	damp=max(damp,1.-smoothstep(.12,.85,over));
	RAINY(damp+=.9*rain*(1.-damp);)
	float plain_soak=smoothstep(.12,.92,damp);
	look.colour*=mix(1.,look.dark,soak);
	occluded*=1.-.4*soak;
#ifdef WET
	// Rain soaks dunes and salt deeper than spray does.
	look.colour*=mix(vec3(1.),mix(vec3(1.),vec3(.80,.85,.98),rained*soft.x)*(1.-.35*rained*hard.z),soak);
	// It runs off a wall before it can shine.
	float shed=1.-rained*smoothstep(.45,1.3,steep);
	soak*=shed;
	plain_soak*=shed;
#endif
	float polish=polished(soft,hard,soak,glaze,contact);
	float sheen=polished(smoothstep(.3,.7,land.soft),smoothstep(.3,.7,land.hard),plain_soak,(1.-smoothstep(.003,.30,run))*level_ground,contact);
	// Mud a tire went through. Where it tore it breaks into crumbs that scatter the sky,
	// where it was smeared it shines, and into a deep rut in level, wet ground water seeps.
	float clay=smoothstep(.35,.65,land.soft.w);
	RAINY(clay=max(clay,bare*rained); sheen=max(sheen,.6*bare*rain);)
	float torn=clay*weight*smoothstep(.003,.03,max(abs(cut),.08*wall_grade));
	if(torn>.01){
		vec4 crumb=textureGrad(clod_map,drift_turn*p*1.21,drift_turn*dx*1.21,drift_turn*dy*1.21);
		slope-=torn*8.*transpose(drift_turn)*(crumb.gb-.5);
		float smear=smoothstep(.35,.65,mix(noise(p*7.),1.-crumb.a,.25)+.25*contact);
		polish=mix(polish,soak*mix(.30,.95,smear),torn);
		sheen=mix(sheen,plain_soak*mix(.30,.95,smear),torn);
		look.colour*=mix(1.,.8,torn*soak);
		float table=mix(.26,.085,smoothstep(.55,.95,damp))-.25*(crumb.r-.5);
		float pool=torn*smoothstep(-.01,.01+footprint,-cut-table)*(1.-smoothstep(.10,.25,steep));
		slope*=1.-pool;
		look.slope*=1.-pool;
		bump*=1.-pool;
		look.colour*=mix(1.,.45,pool);
		polish=mix(polish,1.17,pool);
		sheen=mix(sheen,1.17,pool);
	}
#ifdef WET
	// The small relief of the ground draws the edge of a puddle. On earth its water is murky.
	float puddle=deep>-.02?smoothstep(0.,.005,deep+.014*(fleck-.5)):0.;
	if(puddle>0.){
		up=unit(mix(up,vec3(0.,1.,0.),puddle),up);
		slope*=1.-puddle;
		slope+=puddle*rain_rings(p,texel);
		look.slope*=1.-puddle;
		bump*=1.-puddle;
		look.colour=mix(look.colour*mix(1.,.62,puddle),vec3(.088,.064,.040),puddle*(1.-exp(-38.*max(0.,deep)))*(1.-.9*(hard.x+hard.y+hard.z)));
		polish=mix(polish,1.17,puddle);
		sheen=mix(sheen,1.17,puddle);
	}
#endif
	bump*=1.-min(.8,.7*polish);
	look.slope*=1.-.45*polish;

	vec2 forest_light=vec2(0.);
	if(state.b>.02){
		float fade=smoothstep(economy?22.:37.,economy?43.:65.,dist);
		forest_light=woodland_light(p,fade,mantle);
	}
	shade.y=forest_light.y*.86;

	// The beds that step out of a wall turn its light, near and far alike.
	float beds=close_at.z>0.?0.:bedded(land);
	float grade=beds*steep>.001?ledge_grade(bed_level(p,survey_high),beds,steep,mix(texel,footprint,.5)):0.;
	if(grade!=0.)up=unit(up*vec3(1.+grade,1.,1.+grade),up);

	// Indirect light and screen-space occlusion see the surface and rut
	// walls. Keep sub-centimetre grain normals for sun and headlights so
	// the normal prepass need not run the scan and saltation samplers.
	mat3 view=mat3(VIEW_MATRIX);
	NORMAL=view*leaned(up,slope*.97);
	lit.xyz=unit(view*(leaned(up,slope*.97+bump)+look.slope),NORMAL);

	vec3 colour=look.colour;
	// Finer loose deposits catch more light. Tire-compacted floors stay
	// darker and smooth while displaced shoulders expose fresh grains.
	float clods=coarse>0.?(noise(q*13.)-.5)*coarse:0.;
	float tone=1.+(loose_layer-.5)*.104*soft.x-mix(.32,.194,weight)*trench+bank*(.018+.54*clods);
	// On a churned wall read back the grain-scale fracture edges across
	// the cut. A pressed floor loses the brittle plates on its shoulders.
	if(disturbed>.003){
		vec2 wall_uv=vec2(.77*q.x+.42*q.y,.49*q.x-.91*q.y+wp.y*.73);
		vec4 plates=textureGrad(wind_forms,wall_uv*.33,wx*.33,wy*.33);
		float flake=disturbed*(1.-contact*.89)*smoothstep(.04,.76,length(slope)+bank*.34);
		tone+=clod*flake*((plates.b-.5)*1.02-(1.-plates.a)*.591);
	}
	// Light passes further into damp grains. The sides of a cut carry thin,
	// broken mineral lenses.
	float exposed=firm*clamp(.46+1.35*length(slope),0.,1.);
	if(exposed>.002 && coarse>0.){
		float layers=noise(vec2(.92*q.x+.35*q.y,(wp.y+mantle*.22)*41.));
		tone+=coarse*exposed*((layers-.5)*.21+.092*clods);
	}
	colour*=mix(vec3(1.),vec3(.704,.560,.450),wet*(1.-soak));
	tone*=1.-.137*firm+.046*fill;
	tone*=(1.-.217*contact)*(1.-lip*.377);
	// The indirect term is shaded more strongly than direct sun.
	float under=clamp(ambient_cut,0.,1.);
	colour*=vec3(1.)-under*vec3(.71,.632,.55);
	colour*=1.+.041*bank+.053*fill+.13*rim_light;
	colour*=mix(vec3(1.),vec3(.72,.68,.62),cavity);
	// Freshly turned dry sand is paler and scatters the lower sky.
	float sift=clamp(.78*bank+.63*fill+.41*rim_light,0.,1.)*(1.-max(wet,soak));
	colour*=mix(vec3(1.),vec3(1.06,1.12,1.18),sift);
	colour*=1.-.24*forest_light.x;
	occluded=max(occluded,.5*forest_light.x);
	// Grain-scale skylight loss at the toe of disturbed banks.
	tone*=1.-.16*bank*coarse*(1.-max(0.,dot(lit.xyz,view*key_ray)));
	ALBEDO=bounded(colour*clamp(grain_tint,.20,1.88)*max(.085,tone));

	float rough=mix(look.rough,.20,polish);
	lit.w=clamp(rough-.036*bank-.204*contact-.27*wet-.31*sparkle,mix(.31,.16,polish),.97);
	ROUGHNESS=mix(DRY,.18,sheen);
	SPECULAR=mix(.228+.18*wet,.49,polish);
	// Dunes, sward and leaves drain at once, so they stay dull, and rough rock mirrors little of the sky.
	RAINY(SPECULAR*=1.-rained*(.75*soft.x+.4*soft.y+.6*soft.z+.55*(hard.x+hard.y))*(1.-puddle);)
	// Seen low, wet ground among trees mirrors the wood and not the sky.
	float rise=dot(mat3(INV_VIEW_MATRIX)*VIEW,vec3(0.,1.,0.));
	SPECULAR*=1.-min(.88,forest_light.x*(.88*(1.-smoothstep(.10,.38,rise))+.62));
	AO=(1.-trench*.24-.35*max(0.,lip))*(1.+.22*min(bend,0.))*mix(1.,lie.a,.8);
	AO=clamp(AO*(1.-.74*occluded)*(1.-.56*cavity)*(1.-.79*under)*lump.sky,.043,1.);
	// Glints are part of the light pass, so they respect light angle,
	// occlusion and headlights. No emissive sparkle on a dark night.
}

void light(){
	// Blend smoothly into the skyline of the survey beyond the shadow map.
	float near_shadow=mix(ATTENUATION,1.,shade.x);
	float visibility=ATTENUATION;
	if(LIGHT_IS_DIRECTIONAL){
		visibility=shade.w*min(near_shadow,1.-shade.y)*(1.-clamp(cloud,0.,1.))*(1.-.68*shade.z);
		if(climate==3) visibility=mix(visibility,1.,.56);
	}
	float cosine=max(0.,dot(lit.xyz,LIGHT));
	// Sunlit crowns pass a little warm light down to the forest floor.
	if(LIGHT_IS_DIRECTIONAL)DIFFUSE_LIGHT+=LIGHT_COLOR*vec3(.060,.064,.042)*shade.y/PI;
	// Loose grains scatter light back toward the source. Packed tracks
	// have a narrower sheen, strongest along a raking headlight.
	float pressure=1.-smoothstep(.56,.842,lit.w);
	float grazing=smoothstep(.018,.54,cosine);
	float retro=pow(max(0.,dot(LIGHT,VIEW)),6.);
	float edge=pow(max(0.,1.-clamp(dot(lit.xyz,VIEW),0.,1.)),4.);
	float scatter=.96+(.23*retro+.039*edge)*(1.-.69*pressure);
	vec3 ochre=mix(vec3(1.,.902,.815),vec3(1.),grazing);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ochre*(visibility/PI)*cosine*scatter;
	float spec=pow(max(dot(unit(VIEW+LIGHT,lit.xyz),lit.xyz),0.),mix(21.,91.,pressure));
	// The wetter the ground, the tighter its glint. A broad one turns mud to milk.
	float flash=smoothstep(.30,.48,1.-lit.w)*smoothstep(.05,.20,lit.w)
		*pow(max(dot(reflect(-LIGHT,lit.xyz),VIEW),0.),mix(56.,9.,smoothstep(.18,.55,lit.w)));
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*vec3(1.,.925,.73)*.078*flash;
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*((.012+.039*pressure)*spec+.011*edge)*cosine;
}
