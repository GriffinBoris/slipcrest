#include "res://shaders/clouds.gdshaderinc"
varying float outlook;
#define SUNLIT_GROUND (clamp(outlook,0.,1.)*vec3(.365,.385,.40))
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/foothold.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
// Rock, wood and salt that lie about, see src/world/Strewn.cs. A piece brings
// the colour of its ground, which climbs its foot. Vertex colour, UV and UV2 are
// those of relic.gdshader, but UV2.x counts the fragments of a piece above its kind.
#include "res://shaders/rock_scan.gdshaderinc"
const int WOOD=4,LAVA=7,STONE=8,SANDSTONE=9,SALT=10;
varying vec3 world;
varying vec3 local;
varying vec3 facing;
varying float above;
varying flat float kind;
varying flat vec3 soil;
varying flat float own;
#ifdef SNAG
varying flat float cut;
#endif
varying float wear;
varying vec3 cloudy;
varying float rained;

void vertex(){
	// Alpha has a bit for each fragment that is gone. Below zero it is the number of the
	// only one that is left, with the grain of its old place behind the point.
	int part=int(UV2.x+.5);
	float lost=INSTANCE_CUSTOM.a;
	kind=float(part&31);
	part>>=5;
#ifdef SNAG
	// A trunk is in one piece. Its number is how high up it broke, in steps of a 64th of a metre.
	cut=floor(-1.-lost)/64.*length(MODEL_MATRIX[1].xyz);
#else
	if(lost<0.?part!=int(-lost)-1:(int(lost+.5)>>part&1)==1)VERTEX=vec3(0.);
#endif
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	own=fract(lost<0.?-lost:dot(MODEL_MATRIX[3].xz,vec2(.7131,.3917)));
	float size=length(MODEL_MATRIX[1].xyz);
	// The scan keeps its scale on every size of the same block.
	local=VERTEX*size+own*vec3(17.,31.,23.);
	above=VERTEX.y*size;
	facing=NORMAL;
	wear=UV2.y;
	soil=INSTANCE_CUSTOM.rgb;
	cloudy=under_clouds(world);
	rained=drenched(world.xz,170.);
	FIND_FOOT(world)
	outlook=smoothstep(0.,.42,COLOR.a);
	rim_visibility=ridge_visibility(world,above);
}

void fragment(){
#ifdef SNAG
	// It tears in the tongues of woodland.gdshaderinc.
	if(cut>0. && above<cut+.16*abs(fract(UV.x*7.)*2.-1.)+.10*abs(fract(UV.x*17.+.3)*2.-1.)-.08)discard;
#endif
	int k=int(kind+.5);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	vec3 tint=COLOR.rgb*2.;
	float open=clamp(COLOR.a,0.,1.);
	float broad=texture(grain,world.xz*.083+world.y*vec2(.11,.07)).r;
	float fine=texture(grain,UV*1.7+own).r;
	vec3 ground=bright*soil*(.78+.44*fine)*(.88+.24*broad);
	float hue=dot(soil,vec3(.3,.6,.1));
	vec3 finish;
	float rough;
	if(k==WOOD){
		vec2 q=UV*vec2(1.35,.62)+own;
		vec3 scan=texture(scans,vec3(q,3.)).rgb;
		vec3 f=texture(form,vec3(q,3.)).rgb;
		finish=mix(scan*vec3(1.75,1.30,.92),vec3(dot(scan,vec3(.3,.5,.2)))*vec3(2.05,1.98,1.85),wear*(.75+.25*own))*tint*(.62+.7*broad);
		rough=.62+.35*f.b;
		vec2 ux=dFdx(UV),uy=dFdy(UV);
		vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
		float turn=sign(ux.x*uy.y-ux.y*uy.x);
		vec3 t=(dx*uy.y-dy*ux.y)*turn,b=(dy*ux.x-dx*uy.x)*turn;
		NORMAL=unit(NORMAL+1.5*(f.r*2.-1.)*unit(t,vec3(0.))+1.5*(f.g*2.-1.)*unit(b,vec3(0.)),NORMAL);
	}
	else{
		float layer=k==LAVA?6.:k==SANDSTONE?8.:7.;
		// Beds draw out the cracks of sandstone.
		vec3 q=local*(k==LAVA?vec3(.36):k==SANDSTONE?vec3(.19,.62,.19):vec3(.43));
		Scan scan=rock_scan(facing,q,layer);
		finish=scan.colour;
		rough=scan.rough;
		NORMAL=unit(NORMAL+(k==SALT?.45:1.25)*mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*scan.bend/length(MODEL_MATRIX[1].xyz),NORMAL);
		up=mat3(INV_VIEW_MATRIX)*NORMAL;
		float light=dot(finish,vec3(.3,.6,.1));
		if(k==LAVA){
			finish=lava_skin(finish,smoothstep(.45,.85,broad)*clamp(wear+own-.5,0.,1.))*mix(.45,1.,smoothstep(.01,.10,hue));
			// Lichen likes what stays dry.
			finish=mix(finish,vec3(.21,.20,.165)*(.6+.8*fine),smoothstep(.45,.95,up.y)*smoothstep(.5,.8,broad)*.45*smoothstep(2.,7.,world.y));
		}
		else if(k==SALT){
			finish=salt_skin(finish);
			rough=.55+.35*fine;
		}
		else{
			// Rock of the country it lies in, in beds of slightly other shades.
			vec3 country=soil/max(.02,hue);
			float bed=texture(grain,vec2(local.y*.55,.37+own)).r;
			finish=light*mix(vec3(1.12,1.,.84),country,k==SANDSTONE?.80:.45)*(k==SANDSTONE?1.75:1.35)*(k==SANDSTONE?.70+.6*bed:1.);
			// No paler than a fresh break in the walls around it.
			finish*=mix(1.,1.3*hue,k==SANDSTONE?.85:.5);
			finish*=mix(1.,.62,smoothstep(.55,.85,broad)*.6);
		}
		finish*=tint*(.80+.40*broad)*(.88+.24*own);
	}

	// Loose ground lies on the ledges and banks up against the foot.
	float ledge=smoothstep(.62,.96,up.y)*smoothstep(.30,.75,fine*.6+broad*.5)*(k==LAVA?.30:k==SALT?0.:.55)*smoothstep(1.6,.3,above);
	finish=mix(finish,ground,ledge);
	rough=mix(rough,.95,ledge);
	// The sea wets all that a tide reaches.
	float sea=1.-smoothstep(HIGH_WATER-.25,HIGH_WATER+.65,world.y+.7*(broad-.5)+.3*(fine-.5));
	bool rock=k==LAVA||k==STONE||k==SANDSTONE;
	tide_skin(finish,rough,fine,sea,rock?sea*(1.-smoothstep(HIGH_WATER-.9,HIGH_WATER,world.y+.6*(fine-.5))):0.);
	vec3 face=unit(mat3(INV_VIEW_MATRIX)*NORMAL,vec3(0.,1.,0.));
	settle(finish,rough,face,world,bright,k==SALT?.6:1.);
	NORMAL=mat3(VIEW_MATRIX)*face;

	ALBEDO=bounded(finish*mix(.72,1.,open)*cloudy);
	AO=open;
	ROUGHNESS=clamp(rough,.08,1.);
	SPECULAR=.35;
	DRENCH(rained*clamp(.6+.5*face.y,0.,1.),.62,.7)
}
