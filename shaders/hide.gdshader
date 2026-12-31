shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.150,.118,.086)
#include "res://shaders/ridge_light.gdshaderinc"
// One skin over the bones of an oryx, from tools/oryx.py. COLOR is the coat with
// its occlusion in alpha. UV holds the pull of the neck, plus that of the head,
// and the leg. UV2 holds the pull of the leg's upper and lower bone. A row of
// the pose has the bones of one animal.
uniform sampler2D pose : filter_nearest, repeat_disable;
const vec3 WITHERS=vec3(0.,.104,.43),POLL=vec3(0.,.555,.645);
varying vec3 at;
varying vec3 facing;
varying flat float part;

mat4 bone(int first, int row){
	vec4 x=texelFetch(pose,ivec2(first,row),0),y=texelFetch(pose,ivec2(first+1,row),0),z=texelFetch(pose,ivec2(first+2,row),0);
	return transpose(mat4(x,y,z,vec4(0.,0.,0.,1.)));
}

vec3 turned(vec4 q, vec3 v){
	return v+2.*cross(q.xyz,cross(q.xyz,v)+q.w*v);
}

void vertex(){
	at=VERTEX;
	facing=NORMAL;
	int mark=int(UV.y+.5);
	part=float(mark/8);
	// The neck turns part of the way at its root, so the crest keeps its girth.
	float pull=min(UV.x,1.);
	vec4 shift=texelFetch(pose,ivec2(1,INSTANCE_ID),0),q=texelFetch(pose,ivec2(0,INSTANCE_ID),0);
	q*=q.w<0. ? -1. : 1.;
	q=normalize(mix(vec4(0.,0.,0.,1.),q,pull));
	float bow=.5*shift.w*max(0.,UV.x-1.);
	vec4 nod=vec4(sin(bow),0.,0.,cos(bow));
	vec3 p=WITHERS+turned(q,POLL-WITHERS+turned(nod,VERTEX-POLL))+pull*shift.xyz;
	vec3 n=turned(q,turned(nod,NORMAL));
	if(UV2.x>0.){
		int first=2+6*(mark%8);
		mat4 leg=bone(first,INSTANCE_ID)*(1.-UV2.y)+bone(first+3,INSTANCE_ID)*UV2.y;
		p=mix(p,(leg*vec4(VERTEX,1.)).xyz,UV2.x);
		n=mix(n,mat3(leg)*NORMAL,UV2.x);
	}
	VERTEX=p;
	NORMAL=normalize(n);
	rim_visibility=ridge_visibility((MODEL_MATRIX*vec4(VERTEX,1.)).xyz,1.);
}

// Hair lies back along the trunk and down the legs. Strands are long along x.
vec2 fur(vec2 p){
	p.y+=.012*texture(cloud_cells,p*1.7).r;
	return vec2(texture(cloud_cells,p*vec2(1.6,7.)).r,texture(cloud_cells,p*vec2(6.,34.)).r);
}

void fragment(){
	vec3 w=pow(abs(facing),vec3(4.));
	w/=max(1e-6,w.x+w.y+w.z);
	float down=smoothstep(-.18,-.30,at.y);
	vec2 side=mix(vec2(at.z+.35*at.y,at.y-.35*at.z),at.yz,down);
	vec2 hair=w.x*fur(side)+w.y*fur(at.zx)+w.z*fur(at.yx+.37);
	float locks=hair.x-.5,strand=hair.y-.5;
	float patches=texture(cloud_cells,at.zy*.7+.2).r;
	vec3 coat=COLOR.rgb;
	float horn=step(.5,part)*step(part,1.5),eye=step(1.5,part);
	float pelt=1.-max(horn,eye);
	// Light tips over a darker and warmer root.
	float tip=clamp(.5+.9*locks+.8*strand,0.,1.);
	coat*=mix(vec3(1.),mix(vec3(.60,.53,.46),vec3(1.24,1.23,1.20),tip),pelt);
	// Dust settles on the back and is kicked up over the feet.
	float dust=(.10*max(0.,facing.y)+.34*smoothstep(-.62,-.93,at.y))*smoothstep(.30,.62,patches+.3*locks)*(1.-eye);
	ALBEDO=mix(coat,vec3(.36,.235,.135),dust);
	float relief=pelt*(.0042*locks+.0014*strand)+horn*.0008*strand;
	vec3 u=dFdx(VERTEX),v=dFdy(VERTEX);
	vec3 r=cross(v,NORMAL),s=cross(NORMAL,u);
	float det=dot(u,r);
	vec3 slope=sign(det)*(dFdx(relief)*r+dFdy(relief)*s)/max(abs(det),1e-8);
	NORMAL=normalize(NORMAL-clamp(slope,vec3(-.45),vec3(.45)));
	float edge=1.-max(0.,dot(NORMAL,VIEW));
	ALBEDO*=1.+.45*pelt*edge*edge*edge;
	AO=COLOR.a;
	AO_LIGHT_AFFECT=.35;
	ROUGHNESS=mix(mix(.80-.20*tip,.42,horn),.06,eye);
	SPECULAR=mix(mix(.22,.4,horn),.6,eye);
}
