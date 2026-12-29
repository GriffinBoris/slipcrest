// Keep this projection, blend and wear profile in step with ContactBed.
// Lane distance is measured across the road, in metres.
uniform sampler2D contact_bed : repeat_enable, filter_linear_mipmap;
#include "res://shaders/soil_layers.gdshaderinc"
const mat2 drift_turn = mat2(vec2(.517,.856),vec2(-.856,.517));

float metres(float layer){
	if(layer==GRAVEL)return 3.;
	if(layer==SCREE)return 2.;
	return 1.5;
}
struct BedsUV {
	vec2 a;
	vec2 b;
	float second;
	float blend;
	float lens;
	float ridge;
};
BedsUV bed_projection(vec2 p,float layer,float ore,float wear){
	if(layer==CRUST)p.x-=p.x<0.?-910.:11469.;
	float sx=sin(.179*p.x+.121*p.y);
	float sz=cos(.203*p.y-.082*p.x);
	float bx=sin(.863*p.x-.439*p.y+1.84*sz);
	float bz=sin(.531*p.x+1.017*p.y+1.57*sx);
	float pocket=sin(3.452*p.x+1.897*p.y+2.15*bx+sz);
	float crown=cos(3.971*p.y-2.37*p.x+2.26*bz+sx);
	float w=smoothstep(.12,.88,.5+.27*pocket+.21*crown+.16*bx+.12*sz);
	float other=layer;
	if(layer==GRAVEL){
		other=SCREE;
		w=mix(.032+.58*w,.42+.56*w,ore)*(1.-.65*wear);
	}
	vec2 a=p+vec2(.94*sx+.144*bx,.83*sz+.127*bz);
	vec2 b=p+vec2(.65*sz-.136*bx,.73*sx-.143*bz);
	return BedsUV(a/metres(layer),drift_turn*b*(.847/metres(other))+vec2(.39,.14),
		other,w,.53*pocket+.31*crown+.16*bx,.79+.32*bx+.27*crown);
}
float lane_wear(float pad,float d){
	return max(.16*pad,.71*(1.-smoothstep(.10,.71,abs(d-1.12))));
}
// Signed distance to the bank drives both wear and physical cuts.
// These phases vary continuously across the straights and the corners.
vec3 race_lines(vec2 p,float lane){
	float path=lane+1.43*sin(.047*p.x+.036*p.y)+.63*sin(.139*p.y-.106*p.x);
	float sweep=sin(.262*p.y+.173*p.x);
	float left=abs(path+2.47+.23*sweep);
	float right=abs(path-.89+.49*cos(.154*p.y-.121*p.x));
	float crossing=min(left,right);
	float groove=1.-smoothstep(.088,.395,crossing);
	float edge=1.-smoothstep(.034,.226,abs(crossing-.447));
	float line=1.-smoothstep(2.,8.5,abs(path+.96));
	return vec3(min(.95,line*(.61+.14*sweep)+groove*.28),(.016*edge-.047*groove)*(.84+.24*sweep),groove);
}
// The packed channels match the four height grids in ContactBed. Keep
// component selection explicit for Vulkan backends without dynamic extract.
float surface_sample(vec2 uv,float lod,float layer){
	vec4 h=textureLod(contact_bed,uv,lod);
	float value=layer==GRAVEL?h.r:(layer==CLAY?h.g:(layer==CRUST?h.b:h.a));
	return (value*255.-128.)*.000375;
}
float contact_lift(vec2 p,float d,float pad,float mx,float salt,float span){
	if(pad+mx+salt<=0. && d>=5.4)return 0.;
	float layer=GRAVEL;
	float cover=0.;
	float ore=0.;
	float wear=0.;
	float shoulder=0.;
	float toe=0.;
	float scuff=0.;
	if(salt>0.){
		layer=CRUST;
		cover=salt;
	}else if(mx>0.){
		layer=CLAY;
		cover=smoothstep(0.,.94,mx);
		float lane=length(vec2(p.x-149.,max(0.,abs(p.y+123.)-80.)))-42.;
		vec3 line=race_lines(p,lane);
		wear=line.x;
		scuff=line.y;
		shoulder=smoothstep(3.5,8.5,abs(lane));
	}else{
		cover=max(1.-smoothstep(2.8,5.4,d),smoothstep(.01,.81,pad));
		if(cover<=0.)return 0.;
		ore=1.-smoothstep(49.,82.,distance(p,vec2(338.,370.)));
		wear=lane_wear(pad,d);
		shoulder=smoothstep(2.36,3.44,d)*(1.-smoothstep(3.73,5.4,d));
		toe=1.-smoothstep(.04,.39,abs(d-1.66));
	}
	BedsUV uv=bed_projection(p,layer,ore,wear);
	// Full contact data under both axles. As triangles widen, filter by
	// distance continuously, including vertices shared between LOD rings.
	float lod=max(0.,log2(max(1.,(span-2.8)*1.3)));
	float a=surface_sample(uv.a,lod,layer);
	float b=surface_sample(uv.b,lod,uv.second);
	float w=uv.blend;
	w=smoothstep(.075,.925,w+(b-a)*13.*w*(1.-w));
	float mass=layer==CRUST?.009:.027+.015*ore+.018*shoulder;
	float ridge=.022*toe+.032*shoulder;
	float height=(mix(a,b,w)+uv.lens*mass*(1.-smoothstep(14.,38.,span)))*(1.-.69*wear);
	return cover*(scuff+height+ridge*uv.ridge)*(1.-smoothstep(24.,55.,span));
}
