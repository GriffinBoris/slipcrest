// The scans that everything built or stranded wears, by layer. See tools/landmarks/scans.py.
#include "res://shaders/unit.gdshaderinc"
uniform sampler2DArray scans:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2DArray form:repeat_enable,filter_linear_mipmap;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
// How the bare ground turns its colour into light, as in relic_drift.gdshader.
uniform float bright=.95;

struct Scan {
	vec3 colour;
	float rough;
	vec3 bend;   // Leans the normal, in the axes of q.
};
// Rock has no unwrapping. Blend three projections of the same scan.
Scan rock_scan(vec3 facing,vec3 q,float layer){
	// One that hardly counts is not read.
	vec3 w=pow(abs(unit(facing,vec3(0.,1.,0.))),vec3(6.));
	w=max(w/(w.x+w.y+w.z)-.06,0.);
	w/=w.x+w.y+w.z;
	vec3 qx=dFdx(q),qy=dFdy(q),cx=vec3(0.),cy=vec3(0.),cz=vec3(0.),fx=vec3(.5),fy=vec3(.5),fz=vec3(.5);
	if(w.x>0.){cx=textureGrad(scans,vec3(q.zy,layer),qx.zy,qy.zy).rgb;fx=textureGrad(form,vec3(q.zy,layer),qx.zy,qy.zy).rgb;}
	if(w.y>0.){cy=textureGrad(scans,vec3(q.xz,layer),qx.xz,qy.xz).rgb;fy=textureGrad(form,vec3(q.xz,layer),qx.xz,qy.xz).rgb;}
	if(w.z>0.){cz=textureGrad(scans,vec3(q.xy,layer),qx.xy,qy.xy).rgb;fz=textureGrad(form,vec3(q.xy,layer),qx.xy,qy.xy).rgb;}
	vec3 a=vec3(fx.rg*2.-1.,0.)*w.x,b=vec3(fy.rg*2.-1.,0.)*w.y,c=vec3(fz.rg*2.-1.,0.)*w.z;
	return Scan(cx*w.x+cy*w.y+cz*w.z,fx.b*w.x+fy.b*w.y+fz.b*w.z,vec3(b.x+c.x,a.y+c.y,a.x-b.y));
}
// Fresh glassy skins and rusty clinker.
vec3 lava_skin(vec3 scan,float rust){return mix(scan*vec3(3.0,3.1,3.4),scan*vec3(6.2,3.9,2.7),rust);}
vec3 salt_skin(vec3 scan){return mix(vec3(dot(scan,vec3(.3,.6,.1))),vec3(.33),.72)*2.35;}
// What a rock is as high as a tide reaches: dark, and slimy as far as `slime` says.
void tide_skin(inout vec3 finish,inout float rough,float fine,float sea,float slime){
	finish=mix(finish,vec3(.030,.034,.014)*(.6+fine),.6*slime)*(1.-.5*sea);
	rough=mix(rough,.30+.25*fine,.8*sea);
}
