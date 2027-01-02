shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Blades of grass and fallen leaves on the woodland floor. Every tuft stands on
// a fixed world cell, so both cameras of a split screen see the same plants.
// They grow where the survey that colours the ground has turf and litter.
// Beyond the first reach a grid twice as wide takes over, and then one four times as wide. Their
// tufts are as much broader, so that they cover the ground as well and look no larger.
#include "res://shaders/surface.gdshaderinc"
uniform float reach=12.5;
uniform float ring=3.;   // Tufts in a cell beyond the close ones
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/canopy.gdshaderinc"
#include "res://shaders/lumps.gdshaderinc"
#include "res://shaders/holes.gdshaderinc"
#include "res://shaders/spray.gdshaderinc"
#include "res://shaders/in_view.gdshaderinc"
varying vec3 tint;
varying float thin;
varying flat float kept; // From one down to zero at the end of its range
// How far a tuft has taken on the colour and the light of the ground. At the end of their range
// nothing else may be left of them, or the ground would change there.
varying flat float merged;
varying flat vec3 ground_tint;
varying flat vec3 ground_up;
// The picture of a painted tuft, or a layer below zero for a single blade.
varying vec3 art;
varying flat float rained;
const float SPACING=.35;

void vertex(){
	vec2 origin=MODEL_MATRIX[3].xz;
	float grid=INSTANCE_CUSTOM.z,wide=SPACING*grid;
	vec2 cell=floor(origin/wide)+INSTANCE_CUSTOM.xy;
	vec3 part=VERTEX;
	float index=part.z;
	bool painted=index<0.;
	art=vec3(0.,0.,-1.);
	rained=0.;
	vec2 seed=cell+index*vec2(17.,43.)+grid*vec2(311.,-87.);
	vec2 loose=vec2(grain(seed),grain(seed+24.));
	// Blades gather into tufts. Leaves settle anywhere in the cell.
	vec2 heart=vec2(grain(cell+5.),grain(cell-71.));
	vec2 p=(cell+mix(heart,loose,painted?.86:.52))*wide;
	vec2 scattered=(cell+loose)*wide;
	float dist=length((cell+.5)*wide-origin);
	// Every tuft goes at a distance of its own, or all of them would thin out in one ring.
	float turn=grain(seed+147.);
	vec2 ends=vec2(mix(.60,.86,turn),mix(.72,.98,turn));
	kept=1.-smoothstep(ends.x,ends.y,dist/(reach*grid));
	if(grid>1.)kept*=smoothstep(ends.x,ends.y,2.*dist/(reach*grid));
	merged=.9*smoothstep(.9,3.6,dist/reach);
	if(!painted || -index>ring)kept*=1.-smoothstep(mix(2.,3.5,turn),mix(2.6,4.1,turn),dist);
	VERTEX=vec3(0.);
	NORMAL=vec3(0.,1.,0.);
	Land land=Land(vec4(0.),vec4(0.),0.);
	ground_tint=vec3(0.);
	ground_up=vec3(0.,1.,0.);
	if(kept>.01 && !outside_view(p-CAMERA_POSITION_WORLD.xz,1.5,INV_VIEW_MATRIX,PROJECTION_MATRIX) && hole_at(p)>.2)land=land_at(p);
	if(land.soft.y+land.soft.z>.06){
		vec2 q=wind(p);
		Deposits d=deposits(p,q);
		float mantle=d.mantle,mineral=d.mineral,fleck=d.fleck;
		float mottling=bed_noise(p*.136+.38*fleck+mantle);
		float pick=grain(seed+92.);
		float size=grain(seed-33.);
		float warm=grain(seed+7.);
		// Far tufts have fewer, broader blades for the same cover.
		float bare=trodden(p,land.wear);
		float turf=(1.-bare)*smoothstep(.12,.66,land.soft.y+.52*land.soft.z*mottling+.34*(grain(cell+19.)-.5)+.3*(mottling-.5));
		// A lone tuft must not grow into a bush. The wide grids only carry on what covers the ground.
		kept*=grid>1.?smoothstep(0.,.15*(grid-1.),turf-.12):1.;
		bool blade=painted?pick<turf*2.1-.25:pick<turf*.8;
		float settled=grain(seed+61.);
		float litter=painted?0.:land.soft.z*(1.-.7*bare);
		// Most cells stay bare. Leave before reading tracks and dunes for them.
		if(blade || settled<litter*.90){
		vec2 crowns=vec2(0.);
		vec2 uv=(p-canopy_window.xy)*canopy_window.z;
		if(canopy_window.z>0. && max(abs(uv.x-.5),abs(uv.y-.5))<.49)crowns=textureLod(canopy,uv,0.).rg;
		if(!blade)p=scattered;
		float cut=offset(p);
		float worn=smoothstep(.003,.055,abs(cut)+.10*pressure_at(p));
		vec2 lie=lean_at(p,0.);
		vec2 cover=lump_cover(p,land,lie)*(1.-smoothstep(.001,.017,abs(cut)))*(1.-pressure_at(p));
		float ground=surface_at(p,land,cut,dist)+lump_lift(p,cover,broken(land,cut,0.),dist,.03);
		float a=TAU*grain(seed-7.);
		vec2 lean=vec2(cos(a),sin(a));
		vec2 side=vec2(-lean.y,lean.x);
		vec3 shape=vec3(0.);
		vec2 push=vec2(0.);
		if(blade){
			// Grass bends outward and follows the gusts. Pressed grass lies flat.
			// It grows tall in some patches and stays a short nap in others.
			float lush=smoothstep(.30,.74,bed_noise(p*.43+mantle*2.)*.62+.38*mantle);
			float tall=mix(.055,.150,lush)+(.045+.150*lush)*size*size;
			if(painted)tall=mix(.115,.200,lush)+(.050+.210*lush)*size*size;
			tall*=mix(.4,1.,smoothstep(0.,.45,turf))*(1.-.36*crowns.r);
			float bow=mix((painted?.05:.20)+(painted?.30:.62)*size,1.6,worn);
			float up=part.y;
			vec2 out_at=lean*(tall*bow*up*up);
			push=wind_push(p,SHRUBS)*(tall*up*up*(painted?.16:.24)*(1.-worn));
			float width=.0030*(1.+.8*size)*(1.-pow(max(0.,up),1.6))+.0002;
			// Never thinner than a fraction of a pixel, or it breaks into dots.
			width=max(width,.00052*dist*(1.-up*.8))*kept;
			if(painted){
				bool herb=grain(cell+131.)<.10+.12*(1.-lush)+.35*land.soft.z;
				if(herb)tall*=.72;
				width=tall*mix(.52,.70,warm)*(.9*grid+.03*dist);
				// A card seen from above tips back to show its face.
				vec3 eye=vec3(p.x,ground,p.y)-CAMERA_POSITION_WORLD;
				out_at+=unit(eye.xz,vec2(0.))*(tall*up*smoothstep(.15,.95,-unit(eye,vec3(0.)).y)*.85);
				// A wide card shows several tufts side by side, or they would be drawn out into mats.
				art=vec3((.5+.5*part.x)*grid,1.-up,herb?9.:8.);
			}
			shape=vec3(out_at.x,tall*up*(1.-.86*worn)-(painted?.012:.006),out_at.y);
			shape.xz+=side*(part.x*width);
			NORMAL=unit(vec3(lean.x*.30+side.x*part.x*.35,1.,lean.y*.30+side.y*part.x*.35),vec3(0.,1.,0.));
			vec3 fresh=mix(vec3(.052,.080,.025),vec3(.092,.114,.036),clamp(warm*.55+.6*(mottling-.2),0.,1.));
			float straw=smoothstep(.86,1.15,size+.5*(fleck-.5)+.25*(1.-lush));
			ground_tint=linear_light(textureLod(island_tint,coarse_uv(p),0.).rgb);
			// On the woodland floor they are young green, or they look like holes in the leaves.
			fresh=mix(fresh*(1.+.7*land.soft.z),ground_tint*(.55+.5*warm),.55*(1.-land.soft.z));
			tint=mix(fresh,vec3(.225,.172,.070),painted?.45*straw:straw)*(painted?mix(.95,1.45,up):mix(.22,1.18,up));
			thin=.80;
		}else if(settled<litter*(.16+.74*smoothstep(.02,.40,crowns.g+.35*crowns.r))*(1.-worn)){
			// Fallen leaves, curled at the edges and mostly flat on the peat.
			float leaf=(.016+.026*size*size)*kept;
			float up=part.y;
			float shape_width=sin(PI*clamp(up*.92+.05,0.,1.))*.46;
			shape.xz=lean*((up-.5)*2.*leaf)+side*(part.x*shape_width*leaf);
			float curl=.25+.75*warm;
			shape.y=.004+leaf*curl*(.45*part.x*part.x*step(.01,shape_width)+.7*(up-.4)*(up-.4));
			NORMAL=unit(vec3(side.x*part.x*.5*curl,1.,side.y*part.x*.5*curl)+vec3(lean.x,0.,lean.y)*(up-.5)*.6,vec3(0.,1.,0.));
			tint=mix(vec3(.150,.072,.027),vec3(.420,.232,.070),warm*warm);
			tint=mix(tint,vec3(.330,.300,.075),step(.90,size));
			thin=.25;
		}else shape=vec3(0.);
		vec3 open=(1.-.24*crowns.r)*open_shade(vec3(p.x,ground,p.y));
		rained=drenched(p,300.);
		tint*=open;
		ground_tint*=open;
		ground_up=mat3(VIEW_MATRIX)*unit(vec3(lie.x,1.,lie.y),vec3(0.,1.,0.));
		if(shape!=vec3(0.))VERTEX=vec3(p.x-origin.x,ground-MODEL_MATRIX[3].y,p.y-origin.y)+shape+leaning(shape,push,-lie);
		}
	}
}

void fragment(){
	NORMAL=FRONT_FACING?NORMAL:-NORMAL;
	if((mat3(INV_VIEW_MATRIX)*NORMAL).y<0.)NORMAL=-NORMAL;
	ALBEDO=bounded(tint);
	float cover=1.;
	if(art.z>0.){
		vec2 dx=dFdx(art.xy)*.6,dy=dFdy(art.xy)*.6;
		vec3 tuft=vec3(fract(art.x),art.yz);
		vec4 leaf=textureGrad(sprays,tuft,dx,dy);
		cover=leaf.a;
		ALBEDO=spray_pigment(leaf,ALBEDO*(art.z>8.5?.72:1.15),vec3(.150,.122,.052)*(.35+.65*(1.-art.y)));
		// Grass takes the light as one body. Every card for itself would turn a dark side to a
		// rider who looks towards the sun.
		if(merged<1.)NORMAL=unit(mix(spray_normal(tuft,dx,dy,dFdx(VERTEX),dFdy(VERTEX),NORMAL*mix(1.5,3.,smoothstep(.06,.35,merged)),VIEW),ground_up,merged),ground_up);
		else NORMAL=unit(ground_up,VIEW);
		ALBEDO=mix(ALBEDO,bounded(ground_tint)*mix(1.4,.55,clamp(art.y,0.,1.)),merged);
	}
	ALPHA=cover;
	// A painted tuft that goes loses its thinnest hairs first and stays as tall as it was.
	ALPHA_SCISSOR_THRESHOLD=mix(1.01,.34,kept);
	ROUGHNESS=.80;
	SPECULAR=.14;
	DRENCH(rained*(1.-.7*merged),.66,.10)
	BACKLIGHT=ALBEDO*thin;
}
