// The ground finer than the survey. Matches TerrainField: a wheel feels every
// swell, hummock and stone that is drawn here.
global uniform sampler2D loam_map : repeat_enable, filter_linear_mipmap;
global uniform sampler2D contact_bed : repeat_enable, filter_linear_mipmap;
const mat2 drift_turn=mat2(vec2(.517,.856),vec2(-.856,.517));
const vec3 SCAN=vec3(3.,1.5,2.);  // Metres per tile of the stones, plates and blocks.

// X is the height of long, low swells and Y how softly the grains lie.
vec2 swell(vec2 p){
	vec2 t=p*(TAU/16384.);
	float fold=sin(812.*t.x+351.*t.y+1.53*sin(222.*t.y-173.*t.x));
	float pocket=cos(533.*t.y-229.*t.x+1.21*fold);
	float softness=clamp(.58+.23*fold+.29*pocket,.10,.99);
	float wave=sin(1753.*t.y-732.*t.x+1.61*fold+.76*pocket);
	float curl=cos(2743.*t.x+2292.*t.y+1.47*wave);
	float chop=sin(6113.*t.y-1032.*t.x+1.87*curl+fold);
	return vec2((.038*wave+.017*curl+.008*chop)*(.33+.79*softness),softness);
}
// Loose ribbons and scoured crust, from 1 to -1.
float drift(vec2 p){
	vec2 t=p*(TAU/16384.);
	float stripe=sin(221.*t.y-78.*t.x+2.37*sin(89.*t.x+42.*t.y));
	float lobe=cos(112.*t.x+61.*t.y+1.8*sin(73.*t.y-29.*t.x));
	return 2.*smoothstep(-.84,.84,.71*stripe+.42*lobe+.16*sin(317.*t.x+115.*t.y+2.4*stripe))-1.;
}
// Hummocks, drains and roots: their height, then their gradient.
vec3 hummocks(vec2 p,float lod){
	const mat2 near=mat2(vec2(.92,.38),vec2(-.38,.92));
	const mat2 wide=mat2(vec2(.36,-.31),vec2(.31,.36));
	vec4 a=textureLod(loam_map,near*p/16.+.5/512.,max(0.,lod))*255.-128.;
	vec4 b=textureLod(loam_map,wide*p/16.+vec2(190.5,310.5)/512.,max(0.,lod-1.07))*255.-128.;
	return vec3((.62*a.r+.80*b.r)*.00125,(.62*(a.gb*near)+.80*(b.gb*wide))/224.);
}
// Two bent projections of each scan hide its tile. The picture uses them too.
struct Warp {
	vec2 a;
	vec2 b;
	float blend;
	float lens;
};
Warp warp_at(vec2 p){
	float sx=sin(.179*p.x+.121*p.y);
	float sz=cos(.203*p.y-.082*p.x);
	float bx=sin(.863*p.x-.439*p.y+1.84*sz);
	float bz=sin(.531*p.x+1.017*p.y+1.57*sx);
	float pocket=sin(3.452*p.x+1.897*p.y+2.15*bx+sz);
	float crown=cos(3.971*p.y-2.37*p.x+2.26*bz+sx);
	return Warp(p+vec2(.94*sx+.144*bx,.83*sz+.127*bz),drift_turn*(p+vec2(.65*sz-.136*bx,.73*sx-.143*bz))*.847,
		smoothstep(.12,.88,.5+.27*pocket+.21*crown+.16*bx+.12*sz),.53*pocket+.31*crown+.16*bx);
}
float rubble(vec2 p,vec3 amount,float lod){
	if(amount.x+amount.y+amount.z<=.001)return 0.;
	const vec3 mass=vec3(.027,.009,.042);
	Warp w=warp_at(p);
	float h=0.;
	for(int i=0;i<3;i++){
		vec3 pick=vec3(equal(ivec3(i),ivec3(0,1,2)));
		float share=dot(amount,pick);
		if(share<=.001)continue;
		float size=dot(SCAN,pick);
		float a=(dot(textureLod(contact_bed,w.a/size,lod).rgb,pick)*255.-128.)*.000375;
		float b=(dot(textureLod(contact_bed,w.b/size+vec2(.39,.14),lod).rgb,pick)*255.-128.)*.000375;
		h+=share*(mix(a,b,smoothstep(.075,.925,w.blend+(b-a)*13.*w.blend*(1.-w.blend)))+w.lens*dot(mass,pick));
	}
	return h;
}
// The beds that step out of a wall. Matches TerrainField.Ledges. X is the height of a step and
// Y how much steeper or flatter it makes the wall.
vec2 bed_course(float level,float size,uint kind){
	float at=level/size,bed=floor(at),f=at-bed,t=min(1.,f/.42);
	uint n=uint(int(bed))*2891336453u^kind*747796405u;
	n=((n>>16u)^n)*2246822519u;
	float hard=.88*(.45+.55*float((n>>16u)^n)*2.3283064e-10);
	return hard*vec2(size*(t*t*(3.-2.*t)-f),6.*t*(1.-t)/.42-1.);
}
float bed_level(vec2 p,float high){
	return high+1.1*sin(.021*p.x+.013*p.y+1.3*sin(.017*p.y-.009*p.x))+.22*sin(.37*p.x+.29*p.y+1.7*sin(.21*p.y-.16*p.x));
}
// How far the rock here is made of beds at all.
float bedded(Land land){return (1.-.7*land.wear)*smoothstep(.3,.8,land.hard.x+land.hard.y);}
// Full on a broken wall, faint again where it is all but sheer.
float stepped(float slope){return smoothstep(.8,1.6,slope)*(1.-smoothstep(2.2,4.5,slope));}
// Both sizes of steps on top of each other.
float courses(float level){
	float great=bed_course(level,6.1,1u).x;
	return great+.7*bed_course(level+great,1.7,2u).x;
}
// Points `mesh` metres apart cannot hold every step. Steps too fine for them give way
// to their mean height, so a wall is as tall from afar as under the wheels.
float averaged(float mesh){return smoothstep(1.3,3.2,mesh);}
float ledges(vec2 p,float beds,float mesh){
	if(beds<=0. || sheet_uv(p).z>0.)return 0.;
	vec2 d=vec2(2.,0.);
	float steep=beds*stepped(length(vec2(base(p+d.xy)-base(p-d.xy),base(p+d.yx)-base(p-d.yx)))*.25);
	if(steep<.002)return 0.;
	return steep*mix(courses(bed_level(p,base(p))),1.35,averaged(mesh));
}
// As brink() for the walls of the open island, which are a few metres thick. A point of a coarse
// mesh looks up and down the slope and moves onto the nearer of edge and foot. It has to see the
// steps of the wall as well: at a rim they stand over the survey as a crest two metres wide.
float stepped_bed(vec2 p,float beds){
	float high=bed(p),steep=beds>.002?beds*stepped(length(lean_at(p,0.))):0.;
	return steep<.002?high:high+steep*courses(bed_level(p,high));
}
vec2 crease(vec2 p,float mesh,bool steps){
	vec2 lean=lean_at(p,2.*mesh);
	float steep=length(lean);
	if(steep<.35 || max(abs(p.x),abs(p.y))>=4000.)return p;
	vec2 up=lean/-steep;
	float gap=mesh/3.,beds=steps && mesh<3.2?bedded(land_at(p))*(1.-averaged(mesh)):0.;
	vec3 edge=vec3(0.),foot=vec3(0.);   // Weight, place and the sharpest bend
	float before=0.,here=0.;
	for(int i=-4;i<5;i++){
		float next=stepped_bed(p+up*gap*float(i),beds);
		if(i>-3){
			float bend=(2.*here-before-next)/gap,w=bend*bend*bend*bend;
			if(bend>0.)edge=vec3(edge.xy+w*vec2(1.,float(i-1)),max(edge.z,bend));
			else foot=vec3(foot.xy+w*vec2(1.,float(i-1)),max(foot.z,-bend));
		}
		before=here;
		here=next;
	}
	vec2 way=vec2(edge.y,foot.y)/max(vec2(1e-6),vec2(edge.x,foot.x));
	vec2 clear=smoothstep(vec2(.5),vec2(1.2),vec2(edge.z,foot.z));
	vec2 far=abs(way)-4.*clear;
	return p+up*gap*(far.x<far.y?way.x*clear.x:way.y*clear.y);
}
// Where a point of the ground mesh goes, with the next one `mesh` metres away. The mesh of the
// shadows leaves the steps out.
vec2 settled(vec2 p,float mesh,bool steps){
	return mesh<=.3?p:sheet_uv(p).z>0.?brink(p,mesh):mesh>.5?crease(p,mesh,steps):p;
}
// The same steps as light and shade at any distance: by which part a wall of this slope is
// steeper here, until a pixel is too wide for them.
float ledge_grade(float level,float beds,float slope,float pixel){
	float steep=beds*stepped(slope);
	if(steep<.002 || pixel>3.)return 0.;
	vec2 great=bed_course(level,6.1,1u);
	return steep*(great.y*(1.-smoothstep(1.,3.,pixel))
		+.7*bed_course(level+great.x,1.7,2u).y*(1.+great.y)*(1.-smoothstep(.3,.9,pixel)));
}
// The section of a worn track, blurred to the width of a pixel: X is its height as
// a share of the ruts, Y is one in a rut. Matches TerrainField.Ruts.
vec2 ruts(vec2 p,float blur){
	float away=track_line(p)+.2*sin(.131*p.x+.087*p.y+1.3*sin(.049*p.y-.037*p.x));
	float w=.55+blur;
	float rut=max(0.,1.-(away-.82)*(away-.82)/(w*w)),bank=max(0.,1.-(away-1.75)*(away-1.75)/((w+.05)*(w+.05)));
	rut*=rut*.55/w;
	return vec2(.45*bank*bank*.55/w-rut,rut);
}
// How bare traffic has left this spot. The crown between the ruts keeps its cover.
float trodden(vec2 p,float wear){return wear>.02?min(1.,wear*(.35+1.6*ruts(p,.12).y)):0.;}
// X is the rise over the survey and Y how loose the ground is. The columns are
// those of Mixture.cs. Short relief ends where the mesh cannot hold it. The steps of a
// wall are left out: ask ledges().
vec2 ground_lift(vec2 p,Land land,float span){
	float drifts=land.soft.x+.15*land.hard.w;
	float waves=land.soft.x+.35*land.soft.y;
	float loose=dot(land.soft,vec4(.5,.16,.40,.62))+dot(land.hard,vec4(.06,.05,.08,.24));
	vec2 bed=waves+drifts>.001?swell(p):vec2(0.,.5);
	if(drifts>.001){
		float zone=drift(p);
		loose+=drifts*(mix(bed.y,zone>0.?.995:.08,.69*abs(zone))-.5);
	}
	float h=waves*bed.x*(1.-smoothstep(40.,120.,span));
	float roots=dot(land.soft,vec4(0.,.42,1.,.3));
	if(roots>.001 && span<132.)h+=roots*hummocks(p,log2(max(1.,span*.38))).x*(1.-smoothstep(44.,132.,span));
	if(span<55.)h+=rubble(p,vec3(land.hard.w,land.hard.z+.3*land.hard.y,land.hard.x),
		max(0.,log2(max(1.,(span-2.8)*1.3))))*(1.-smoothstep(24.,55.,span));
	h*=1.-.7*land.wear;
	float wear=land.wear;
	if(wear>.02 && span<90.){
		vec2 track=ruts(p,.01*span);
		h+=.5*(dot(land.soft,vec4(.054,.05,.11,.12))+dot(land.hard,vec4(.03,.03,.04,.05)))*wear*track.x*(1.-smoothstep(50.,90.,span));
		wear*=.6+.4*track.y;
	}
	return vec2(h,mix(clamp(loose,0.,1.),.12,.8*wear));
}
// Ground with edges that fall between the points of a coarse ring has tiles of its own, which stay
// fine at any distance. Walls.cs lays them out and the rings leave them out. X counts which of the
// four tiles at the corners of this square draw, Y which of them have no need to.
global uniform sampler2D island_walls : repeat_disable, filter_nearest;
uniform float walls_from=187.;   // Up to here the rings are as fine themselves
const float WALL_TILE=80.;
vec2 walled(vec2 p,float reach,vec2 rider){
	vec2 found=vec2(0.);
	for(int i=0;i<4;i++){
		vec2 tile=floor((p+reach*vec2(ivec2(i&1,i>>1)*2-1))/WALL_TILE);
		bool rough=texelFetch(island_walls,clamp(ivec2(tile)+51,ivec2(0),ivec2(101)),0).r>.5;
		vec2 far=abs((tile+.5)*WALL_TILE-rider)+.5*WALL_TILE;
		found+=vec2(float(rough && max(far.x,far.y)>walls_from),float(!rough));
	}
	return found;
}
