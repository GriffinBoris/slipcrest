shader_type spatial;
render_mode cull_back,world_vertex_coords;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.34,.355,.34)
#define SHADED_GROUND .62
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/tideline.gdshaderinc"
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 wp;

void vertex(){
	wp=VERTEX;
	float span=distance(wp.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz);
	float weight=smoothstep(.016,.26,UV.x)*smoothstep(-.82,1.85,wp.y);
	VERTEX.y-=3.26*(1.-weight)+min(8.,max(.9,wp.y*.53))*(1.-smoothstep(14.,25.,span));
	VERTEX.y-=max(.0,wp.y)*smoothstep(1320.,1600.,span);
	rim_visibility=ridge_visibility(wp,0.)*(1.-cloud_shade(wp));
}

void fragment(){
	vec3 dx=dFdx(wp),dy=dFdy(wp);
	vec3 geom=normalize(cross(dx,dy));
	vec3 norm=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	if(dot(geom,norm)<0.)geom=-geom;
	norm=normalize(mix(norm,geom,.21));
	vec2 across=vec2(wp.x+.57*wp.z,.93*wp.z-.46*wp.x);
	vec2 coord=vec2(across.x,wp.y-.17*across.y);
	float mass=texture(cloud_cells,coord*.00631).r;
	float barnacle=texture(cloud_cells,vec2(wp.x+.47*wp.y,wp.z-.86*wp.y)*.23).r;
	vec3 tide=tideline(wp,norm,mass,barnacle);
	float wet=max(tide.x,.55*(1.-smoothstep(.8,3.1,wp.y+.62*(mass-.5))));
	float iron=texture(cloud_cells,coord*.0184+mass*.117).g;
	float fractures=texture(cloud_cells,vec2(.025*across.y,.005*wp.y)+mass*.16).r;
	vec3 p=wp+vec3(1.7*iron,2.64*fractures,.43*mass);
	Outcrop wall=cliff_surface(p,norm,dx,dy,iron,fractures,estuary_map,estuary_map,vec3(10.,11.,19.5));
	float close=1.-smoothstep(46.,225.,length(VERTEX));
	vec3 tint=wall.tint;
	vec3 perturb=wall.slope;
	float loss=wall.occlusion;
	if(close>.0){
		Outcrop marks=cliff_layer(wp,norm,dx,dy,mass,iron,estuary_map,estuary_map,vec3(10.,11.,3.7));
		tint*=mix(vec3(1.),marks.tint,close*.72);
		perturb+=marks.slope*close*.74;
		loss+=.67*marks.occlusion*close;
	}
	Joints joints=rock_joints(wp,norm,dx,dy);
	perturb+=joints.slope;
	float sun=clamp(UV.y,.18,1.);
	float meadow=smoothstep(.37,.72,norm.y)*smoothstep(4.,14.,wp.y)*smoothstep(.11,.87,mass+.54*iron);
	vec3 basalt=mix(vec3(.082,.080,.077),vec3(.232,.206,.170),smoothstep(.15,.83,.47*iron+.53*mass));
	basalt=mix(basalt,vec3(.085,.119,.046),meadow*.92);
	basalt=tide_stain(basalt*mix(1.,.72,wet),tide,barnacle);
	basalt*=(1.-.55*joints.crack)*(1.+.42*joints.tone);
	loss=min(.85,loss+.45*joints.crack);
	ALBEDO=basalt*mix(vec3(.27),max(tint,vec3(.076)),.82)*(.72+.34*sun)*(.91+.37*fractures);
	NORMAL=normalize(mat3(VIEW_MATRIX)*(norm+perturb*.94));
	SPECULAR=.18+.21*wet;
	ROUGHNESS=mix(.63+.27*wall.roughness,.32,wet);
	AO=clamp(mix(.34,1.,sun)*(1.-loss),.30,1.);
}
