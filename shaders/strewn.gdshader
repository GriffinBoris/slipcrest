shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
varying float outlook;
#define SUNLIT_GROUND (outlook*vec3(.365,.385,.40))
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/foothold.gdshaderinc"
// Rock, wood and salt that lie about, see src/world/Strewn.cs. A piece brings
// the colour of its ground and how wet that is. Both climb its foot. Vertex
// colour, UV and UV2 are those of relic.gdshader.
uniform sampler2DArray scans:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2DArray form:repeat_enable,filter_linear_mipmap;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
// How the bare ground turns its colour into light, as in relic_drift.gdshader.
uniform float bright=.95;
// The mark of a high tide in metres. Rock stays dark below it.
uniform float tide=1.1;
const int WOOD=4,LAVA=7,STONE=8,SANDSTONE=9,SALT=10;
varying vec3 world;
varying vec3 local;
varying vec3 facing;
varying float above;
varying flat float kind;
varying flat vec4 soil;
varying flat float own;
varying float wear;
varying vec3 cloudy;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	own=fract(dot(MODEL_MATRIX[3].xz,vec2(.7131,.3917)));
	float size=length(MODEL_MATRIX[1].xyz);
	// The scan keeps its scale on every size of the same block.
	local=VERTEX*size+own*vec3(17.,31.,23.);
	above=VERTEX.y*size;
	facing=NORMAL;
	kind=floor(UV2.x+.5);
	wear=UV2.y;
	soil=INSTANCE_CUSTOM;
	cloudy=under_clouds(world);
	FIND_FOOT(world)
	outlook=smoothstep(0.,.42,COLOR.a);
	rim_visibility=ridge_visibility(world,above);
}

void fragment(){
	int k=int(kind+.5);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	vec3 tint=COLOR.rgb*2.;
	float open=COLOR.a;
	float broad=texture(grain,world.xz*.083+world.y*vec2(.11,.07)).r;
	float fine=texture(grain,UV*1.7+own).r;
	vec3 ground=bright*soil.rgb*(.78+.44*fine)*(.88+.24*broad);
	float hue=dot(soil.rgb,vec3(.3,.6,.1));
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
		NORMAL=normalize(NORMAL+1.5*(f.r*2.-1.)*t/max(1e-7,length(t))+1.5*(f.g*2.-1.)*b/max(1e-7,length(b)));
	}
	else{
		float layer=k==LAVA?6.:k==SANDSTONE?8.:7.;
		vec3 w=pow(abs(normalize(facing)),vec3(6.));
		w=max(w/(w.x+w.y+w.z)-.06,0.);
		w/=w.x+w.y+w.z;
		// Beds draw out the cracks of sandstone.
		vec3 q=local*(k==LAVA?vec3(.36):k==SANDSTONE?vec3(.19,.62,.19):vec3(.43));
		vec3 qx=dFdx(q),qy=dFdy(q),cx=vec3(0.),cy=vec3(0.),cz=vec3(0.),fx=vec3(.5),fy=vec3(.5),fz=vec3(.5);
		if(w.x>0.){cx=textureGrad(scans,vec3(q.zy,layer),qx.zy,qy.zy).rgb;fx=textureGrad(form,vec3(q.zy,layer),qx.zy,qy.zy).rgb;}
		if(w.y>0.){cy=textureGrad(scans,vec3(q.xz,layer),qx.xz,qy.xz).rgb;fy=textureGrad(form,vec3(q.xz,layer),qx.xz,qy.xz).rgb;}
		if(w.z>0.){cz=textureGrad(scans,vec3(q.xy,layer),qx.xy,qy.xy).rgb;fz=textureGrad(form,vec3(q.xy,layer),qx.xy,qy.xy).rgb;}
		finish=cx*w.x+cy*w.y+cz*w.z;
		rough=fx.b*w.x+fy.b*w.y+fz.b*w.z;
		vec3 a=vec3(fx.rg*2.-1.,0.)*w.x,b=vec3(fy.rg*2.-1.,0.)*w.y,c=vec3(fz.rg*2.-1.,0.)*w.z;
		vec3 bend=vec3(b.x+c.x,a.y+c.y,a.x-b.y);
		NORMAL=normalize(NORMAL+(k==SALT?.45:1.25)*mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*bend/length(MODEL_MATRIX[1].xyz));
		up=mat3(INV_VIEW_MATRIX)*NORMAL;
		float light=dot(finish,vec3(.3,.6,.1));
		if(k==LAVA){
			finish=mix(finish*vec3(3.0,3.1,3.4),finish*vec3(6.2,3.9,2.7),smoothstep(.45,.85,broad)*clamp(wear+own-.5,0.,1.))*mix(.45,1.,smoothstep(.01,.10,hue));
			// Lichen likes what stays dry.
			finish=mix(finish,vec3(.21,.20,.165)*(.6+.8*fine),smoothstep(.45,.95,up.y)*smoothstep(.5,.8,broad)*.45*smoothstep(2.,7.,world.y));
		}
		else if(k==SALT){
			finish=mix(vec3(light),vec3(.33),.72)*2.35;
			rough=.55+.35*fine;
		}
		else{
			// Rock of the country it lies in, in beds of slightly other shades.
			vec3 country=soil.rgb/max(.02,hue);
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
	float sea=1.-smoothstep(tide-.25,tide+.65,world.y+.7*(broad-.5)+.3*(fine-.5));
	if(k==LAVA||k==STONE||k==SANDSTONE){
		float slime=sea*(1.-smoothstep(tide-.9,tide,world.y+.6*(fine-.5)));
		finish=mix(finish,vec3(.030,.034,.014)*(.6+fine),slime*.6);
	}
	finish*=mix(1.,.50,sea);
	rough=mix(rough,.30+.25*fine,sea*.8);
	vec3 face=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	settle(finish,rough,face,texture(grain,world.xz*.31).r,fine,bright,k==SALT?.6:1.);
	NORMAL=normalize(mat3(VIEW_MATRIX)*face);

	ALBEDO=finish*mix(.72,1.,open)*cloudy;
	AO=open;
	ROUGHNESS=clamp(rough,.06,1.);
	SPECULAR=.35;
}
