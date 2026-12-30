shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/soil_tint.gdshaderinc"
#include "res://shaders/shore_sand.gdshaderinc"
render_mode skip_vertex_transform, cull_disabled, blend_mix, depth_draw_never;

// A fragment's random state depends only on its initial size and slot
// inside a packet, never frame time, camera, player or live-list index.
vec3 sample_grain(float id){
	vec3 a=fract(vec3(id)*vec3(.1031,.1379,.0973));
	a+=dot(a,a.yzx+33.33);
	return fract((a.xxy+a.yzz)*a.zyx);
}

// Seed, turn, lump and gloss. A lump is a torn clod with its own outline.
varying vec4 shard;

void vertex(){
	float i=VERTEX.z;
	vec2 corner=VERTEX.xy;
	vec3 v=INSTANCE_CUSTOM.xyz;
	float age=INSTANCE_CUSTOM.w;
	float mass=COLOR.r*5.263;
	bool water=COLOR.b>=1.;
	float wet=water ? .15 : COLOR.g;
	vec3 u=sample_grain(i+COLOR.b*37.93);
	float grit=fract(dot(u,vec3(1.79,2.41,3.63)));
	float chip=step(i,.5);
	vec2 soil=soil_at(MODEL_MATRIX[3].xyz);
	float clay=water ? 0. : clay_at(MODEL_MATRIX[3].xyz,COLOR.g);
	// Clay and peat both tear, so they share their shape but not their tint.
	float sticky=max(soil.x,clay);
	// Dry sand leaves in crumbs that soon break up. Wet peat tears off in
	// clods, with strings and drops of mud between them.
	float lump=water ? 0. : step(i,mix(5.5,13.5,max(sticky,.45*wet)));
	// A large clump stays at the integrated centre. Individual dry grains
	// scatter as the clump breaks up, lose momentum and lag in its wake.
	vec3 dr=u*2.-1.;
	float drag=(1.-.66*wet)*(1.-chip)*(1.-.35*lump);
	float launch_speed=length(v);
	float spread=.019+age*(.54+.026*launch_speed)/(1.+1.4*age);
	// Split each packet along a fan on the axle side of the roost.
	vec3 wing=vec3(-v.z,0.,v.x)/max(.4,length(v.xz));
	vec3 scatter=(dr*vec3(.84,.61,.84)+wing*dr.x*.87)*spread;
	scatter-=v*(.132*age*age*(1.-grit));
	// Fast dry packets shed three coarse chips. Use packet age so freezing
	// and scrubbing the replay reproduce the same shape without an emitter.
	float fracture=smoothstep(.035,.18,age)*(1.-smoothstep(.29,.52,age));
	fracture*=(1.-.79*wet)*smoothstep(3.,11.,launch_speed)*step(.5,i)*(1.-step(3.5,i));
	scatter+=fracture*(dr*vec3(.075,.092,.075)-v*(.045*age));
	vec3 center=MODELVIEW_MATRIX[3].xyz+(mat3(VIEW_MATRIX)*scatter)*drag;
	float size=mix(.00142+.0037*grit*grit,.0067+.0031*grit,chip);
	float crumb=mix(.0034+.0068*grit*grit,.0052+.0128*grit*grit,sticky);
	size=mix(size,crumb*mix(1.-.62*smoothstep(.10,.55,age),1.,max(sticky,wet)),lump);
	size*=1.-sticky*(1.-lump)*step(.46,u.z);
	if(water)size=.0011+.0030*pow(grit,5.);
	size*=1.+fracture*(1.16+.84*grit);
	size*=sqrt(mass)*mix(1.,1.14,wet)*COLOR.a*smoothstep(.59,2.64,-center.z);
	// Align the camera-facing grain to its projected motion and keep the
	// shutter short even when the rear wheel spins at the limiter.
	vec3 local=(mat3(VIEW_MATRIX)*v);
	vec2 travel=local.xy+center.xy*local.z/max(.25,-center.z);
	travel+=.62*dr.xy;
	float speed=length(travel);
	vec2 dir=travel/max(.01,speed);
	vec2 across=vec2(-dir.y,dir.x);
	float shutter=min((1.17+1.75*u.y)*size,.00165*speed)*(1.-.62*lump);
	if(water)shutter=min(2.6*size,.0021*speed);
	float nearby=smoothstep(.9,2.9,-center.z);
	COLOR.a=(.82-.13*shutter/max(.0001,size))*nearby;
	center.xy+=dir*(corner.y*(size+shutter))+across*(corner.x*size*.78);
	VERTEX=center;
	NORMAL=vec3(0.,0.,1.);
	UV=corner;
	float glint=.5+.5*sin(dot(dr,vec3(6.95,8.45,4.86))+age*(28.+grit*15.));
	COLOR.rgb=mix(vec3(.164,.073,.032),vec3(.645,.395,.19),.12+.67*grit+.21*glint)*shore_sand(MODEL_MATRIX[3].z);
	COLOR.rgb*=mix(vec3(mix(1.,.51,wet)),CLAY,clay)*(1.-.30*chip-.23*fracture-.20*lump);
	vec3 peat=mix(vec3(.021,.012,.006),vec3(.128,.074,.037),.10+.62*grit+.20*glint);
	// Turf goes up with the soil below it.
	peat=mix(peat,vec3(.070,.105,.022)*(.6+.8*grit),step(.955,u.y)*step(.5,i));
	vec3 stone=mix(vec3(.040,.039,.038),vec3(.26,.245,.22),.10+.6*grit+.2*glint);
	COLOR.rgb=mix(mix(COLOR.rgb,peat,soil.x),stone,soil.y);
	shard=vec4(u.x*TAU,age*(5.+17.*u.z)*sign(dr.y),lump,max(.85*sticky,.6*wet)*(1.-soil.y));
	if(water){
		// Drops thrown from a peat pool carry some of it with them.
		COLOR.rgb=mix(vec3(.34,.47,.50),vec3(1.24,1.33,1.38),.30*grit+.70*glint*glint);
		COLOR.rgb*=mix(vec3(1.),vec3(.60,.46,.32),.8*soil.x);
		COLOR.a*=.86;
	}
}

void fragment(){
	float r2=dot(UV,UV);
	// Taper the short exposure at each end. The coarser chips have
	// a sharper silhouette than the faster, stretched grains.
	ALPHA=(1.-smoothstep(.32,1.,r2))*COLOR.a;
	vec3 n=vec3(UV,1.-.42*r2);
	if(shard.z>.5){
		// A torn outline that turns as the clod tumbles, with a pitted face.
		float a=atan(UV.y,UV.x)+shard.x+shard.y;
		float rim=.79+.10*sin(2.*a+shard.x*3.)+.07*sin(3.*a+shard.x*7.)+.045*sin(7.*a+shard.x*5.);
		float r=sqrt(r2)/rim;
		ALPHA=(1.-smoothstep(1.-1.6*fwidth(r),1.,r))*COLOR.a*1.2;
		vec2 q=mat2(vec2(cos(shard.y),sin(shard.y)),vec2(-sin(shard.y),cos(shard.y)))*UV;
		vec2 pit=vec2(sin(q.y*6.3+shard.x*9.)+.6*sin(q.x*11.+shard.x*4.),sin(q.x*7.1-shard.x*5.)+.6*sin(q.y*12.7+shard.x*8.));
		n=vec3(UV/rim+.27*pit,sqrt(max(.04,1.-min(1.,r*r))));
	}
	NORMAL=normalize(n);
	ALBEDO=COLOR.rgb*open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ROUGHNESS=mix(.88,.30,max(0.,shard.w));
	SPECULAR=.14+.32*max(0.,shard.w);
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),3.);
	float cosine=max(0.,dot(NORMAL,LIGHT));
	// A clod is solid. Only loose grains and drops pass the sun through.
	float solid=step(.5,shard.z);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(ATTENUATION/PI)*mix(.17+.44*cosine+.42*through,.05+.90*cosine,solid);
	SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*shard.w*solid*.24*pow(max(0.,dot(NORMAL,normalize(VIEW+LIGHT))),34.);
}
