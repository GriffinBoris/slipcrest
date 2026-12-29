shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode skip_vertex_transform, cull_disabled, blend_mix, depth_draw_never;

// A fragment's random state depends only on its initial size and slot
// inside a packet, never frame time, camera, player or live-list index.
vec3 sample_grain(float id){
	vec3 a=fract(vec3(id)*vec3(.1031,.1379,.0973));
	a+=dot(a,a.yzx+33.33);
	return fract((a.xxy+a.yzz)*a.zyx);
}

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
	// A large clump stays at the integrated centre. Individual dry grains
	// scatter as the clump breaks up, lose momentum and lag in its wake.
	vec3 dr=u*2.-1.;
	float drag=(1.-.66*wet)*(1.-chip);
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
	if(water)size*=1.68;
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
	float shutter=min((1.17+1.75*u.y)*size,.00165*speed);
	float nearby=smoothstep(.9,2.9,-center.z);
	COLOR.a=(.82-.13*shutter/max(.0001,size))*nearby;
	center.xy+=dir*(corner.y*(size+shutter))+across*(corner.x*size*.78);
	VERTEX=center;
	NORMAL=vec3(0.,0.,1.);
	UV=corner;
	float glint=.5+.5*sin(dot(dr,vec3(6.95,8.45,4.86))+age*(28.+grit*15.));
	COLOR.rgb=mix(vec3(.164,.073,.032),vec3(.645,.395,.19),.12+.67*grit+.21*glint);
	COLOR.rgb*=mix(1.,.51,wet)*(1.-.30*chip-.23*fracture);
	if(water){
		COLOR.rgb=mix(vec3(.25,.55,.52),vec3(1.4,1.52,1.57),.42*grit+.58*glint);
		COLOR.a*=.72;
	}
}

void fragment(){
	// Taper the short exposure at each end. The coarser chips have
	// a sharper silhouette than the faster, stretched grains.
	ALPHA=(1.-smoothstep(.32,1.,dot(UV,UV)))*COLOR.a;
	NORMAL=normalize(vec3(UV,1.-.42*dot(UV,UV)));
	ALBEDO=COLOR.rgb*open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ROUGHNESS=.84;
	SPECULAR=.14;
}

void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),3.);
	float cosine=max(0.,dot(NORMAL,LIGHT));
	DIFFUSE_LIGHT+=LIGHT_COLOR*(ATTENUATION/PI)*(.17+.44*cosine+.42*through);
}
