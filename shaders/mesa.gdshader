shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/footing.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#define SUNLIT_GROUND vec3(.130,.112,.090)
#include "res://shaders/ridge_light.gdshaderinc"
varying vec3 world;
varying float over;
varying float reach;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	float rise=world.y-MODEL_MATRIX[3].y;
	over=world.y-base(world.xz);
	// Pillars and arches stop far more sand than a boulder does.
	reach=mix(.20,.55,smoothstep(2.6,5.5,length(VERTEX.xz)));
	rim_visibility=ridge_visibility(world,rise);
}

void fragment() {
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 facing=mat3(INV_VIEW_MATRIX)*n;
	vec3 dx=dFdx(world), dy=dFdy(world);
	float footprint=max(length(dx),length(dy));
	// Horizontal bedding is continuous across adjacent columns. Local
	// fractures and erosion interrupt it at several scales.
	vec2 uv = vec2(world.x + world.z * .68, world.y + world.z * .25);
	float block = texture(cloud_cells, uv*.053).r;
	// This projection stretches on a slope, so look straight down on those.
	float slab=smoothstep(.40,.72,abs(facing.y));
	float rough = mix(texture(cloud_cells,uv*.46).r,texture(cloud_cells,world.xz*.46).r,slab);
	float grit = mix(texture(cloud_cells,uv*2.74).r,texture(cloud_cells,world.xz*2.74).r,slab);
	float level = world.y + world.x*.06 + 2.1*(block-.5);
	float band = texture(cloud_cells,vec2(uv.x*.0046,level*.021)).r;
	float lamina = texture(cloud_cells,vec2(uv.x*.013+.4,level*.27+.05*rough)).r;
	vec3 clay = mix(vec3(.345,.128,.066),vec3(.598,.268,.122),smoothstep(.22,.78,band));
	clay = mix(clay,vec3(.690,.412,.236),smoothstep(.58,.72,band+.16*(lamina-.5))*.62);
	clay=mix(vec3(dot(clay,vec3(.34,.56,.10))),clay,.84);
	clay *= .70 + .30*rough + .20*grit;
	clay *= mix(1.,.74+.52*lamina,1.-smoothstep(.05,.5,footprint));
	// The same iron-red beds as the canyon walls behind them.
	clay*=vec3(.90,.76,.66);
	float upright=1.-smoothstep(.35,.8,abs(facing.y));
	// Water leaves dark manganese streaks below each lip on the old faces.
	float along=world.x*.83-world.z*.56;
	float run=texture(cloud_cells,vec2(along*.115,world.y*.0085+.3)).r;
	float drip=texture(cloud_cells,vec2(along*.47+.6,world.y*.021)).r;
	float varnish=smoothstep(.50,.71,run*.72+drip*.34+.10*(block-.5))*upright;
	clay=mix(clay,clay*vec3(.44,.37,.37)+vec3(.006,.004,.006),.68*varnish);
	vec3 u=dFdx(VERTEX), v=dFdy(VERTEX);
	vec3 r=cross(v,n), s=cross(n,u);
	// Screen differences are constant over two by two pixels. Give them only
	// smooth forms and leave the grain to the scan, or the light breaks into blocks.
	float worn=texture(cloud_cells,uv*.46,2.5).r;
	float h = .15*block + .057*worn + (.030*band+.052*lamina)*upright;
	float det=dot(u,r);
	NORMAL = normalize(n - sign(det)*(dFdx(h)*r+dFdy(h)*s)/max(.000001,abs(det)));
	float detail=1.-smoothstep(70.,190.,length(VERTEX));
	float shade=0.;
	float roughness=.93;
	if(detail>.001){
		Outcrop wall=cliff_surface(world,facing,dx,dy,block,rough,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
		// The scan is as red as the strata. Take its shading, not its hue twice.
		clay*=mix(vec3(1.),mix(vec3(dot(wall.tint,vec3(.27,.61,.12))),wall.tint,.38),detail);
		NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*wall.slope*detail*1.15);
		shade=wall.occlusion*detail;
		roughness=mix(roughness,.14+.81*wall.roughness,detail);
	}
	// Wind drops sand on every ledge, and banks it against the foot.
	float lodged=smoothstep(.62,1.02,facing.y+.46*(rough-.5)+.13*(grit-.5)-.7*shade);
	vec2 foot=footing(world.xz,over,reach,grit);
	NORMAL=normalize(mix(NORMAL,mat3(VIEW_MATRIX)*bank_normal(facing,foot.x),foot.x));
	lodged=max(lodged,max(foot.x,.62*foot.y*(.55+.9*grit)));
	clay=mix(clay,vec3(.560,.352,.196)*(.86+.24*grit),max(lodged*.82,foot.x));
	shade*=1.-lodged;
	roughness=mix(roughness-.10*varnish,.95,lodged);
	// In a mountain's shade only blue sky lights the rock. The environment map
	// still holds a sunlit desert below the horizon, so take that share away.
	vec3 skylit=vec3(.74,.90,1.10)*(.60+.30*max(0.,facing.y));
	ALBEDO=clay*mix(COLOR.r,1.,foot.x)*mix(skylit,vec3(1.),rim_visibility);
	AO=(1.-shade)*mix(1.,COLOR.r,.5);
	ROUGHNESS=roughness;
	SPECULAR=.22;
}
