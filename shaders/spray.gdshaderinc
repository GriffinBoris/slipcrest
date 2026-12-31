#include "res://shaders/unit.gdshaderinc"
// Leaves from the artwork of tools/boughs.py. The meshes and the views that
// tools/stand_bake.gd draws of them share this, so near and far plants match.
uniform sampler2DArray sprays : repeat_disable,filter_linear_mipmap_anisotropic;
uniform sampler2DArray spray_form : repeat_disable,filter_linear_mipmap;

// The second pigment of a coastal spray: twigs, straw on the grasses, or seed heads.
vec3 spray_second(float layer){
	return layer<3.5 || layer>6.5?vec3(.130,.096,.064):layer<5.5?vec3(.235,.168,.072):vec3(.170,.092,.040);
}

// Red is the light on the leaf and green its hue. Blue marks twigs, straw and seed.
vec3 spray_pigment(vec4 leaf,vec3 tint,vec3 second){
	vec3 blade=tint*(.17+.25*leaf.r+1.80*leaf.r*leaf.r)*mix(vec3(.78,.90,1.02),vec3(1.24,1.10,.90),leaf.g);
	return mix(blade,second*(.30+1.10*leaf.r),leaf.b);
}

// A spray seen from its edge is a streak. The ones around it fill the gap.
float spray_cover(float cover,vec3 px,vec3 py,vec3 view){
	return cover*smoothstep(.10,.30,abs(dot(unit(cross(px,py),vec3(0.)),view)));
}

// The normal of a single leaf, on the side that the camera sees. The crown bends
// it outwards, so a whole bough still catches the sun as one body.
vec3 spray_normal(vec3 uv,vec2 dx,vec2 dy,vec3 px,vec3 py,vec3 crown,vec3 view){
	vec2 tilt=textureGrad(spray_form,uv,dx,dy).rg*2.-1.;
	float turn=sign(dx.x*dy.y-dx.y*dy.x);
	vec3 right=unit((px*dy.y-py*dx.y)*turn,vec3(0.));
	vec3 up=unit((px*dy.x-py*dx.x)*turn,vec3(0.));
	vec3 face=unit(cross(px,py),view);
	face*=sign(dot(face,view));
	float side=sign(dot(cross(right,up),view));
	vec3 leaf=(right*tilt.x+up*tilt.y)*side+face*sqrt(max(.04,1.-dot(tilt,tilt)));
	return unit(crown+leaf*1.05,face);
}
