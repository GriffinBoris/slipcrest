shader_type spatial;
render_mode world_vertex_coords, blend_mix, depth_draw_never, cull_disabled, unshaded;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 flow;
varying vec4 puff;
varying vec2 lamp;    // sunlight and the storm around the wisp
varying vec3 earth;

// Each cell repeatedly sheds a wisp. The material follows the integrated
// gust, so a lull slows existing wisps without teleporting them. Cells are
// selected by world position, independent of player index or camera heading.
void vertex(){
	bool far_field=INSTANCE_ID>=441;
	float spacing=far_field?31.:7.6;
	int n=INSTANCE_ID%441;
	vec2 cell=floor(MODEL_MATRIX[3].xz/spacing)+vec2(float(n%21),float(n/21))-10.;
	vec2 key=cell+(far_field?vec2(197.,-43.):vec2(0.));
	float duration=spacing*(far_field?1.58:2.78)*(.8+.4*grain(key));
	vec2 gale=storm_wind(cell*spacing);
	vec2 way=dust_front.y==0.?downwind:unit(mix(downwind,dust_path.xy,smoothstep(0.,8.,gale.y)),downwind);
	float life=(flow.x+gale.x)/duration+grain(key+71.);
	key+=vec2(-83.,273.)*floor(life);
	float f=fract(life);
	float a=grain(key+130.);
	float b=grain(key-94.);
	vec2 start=(cell+vec2(a,b))*spacing;
	vec2 pos=start+way*((f-.5)*duration)+across*(flow.y+.67*sin(f*5.+b*TAU));
	float range=length(pos-CAMERA_POSITION_WORLD.xz)/spacing;
	float visible=smoothstep(.6,1.8,range)*(1.-smoothstep(6.,8.,range));
	float gust=smoothstep(1.4,6.8,flow.z+gale.y);
	float envelope=smoothstep(.0,.28,f)*(1.-smoothstep(.53,1.,f));
	float h=base(pos);
	float rise=h-base(pos-downwind*spacing*.64);
	float fall=h-base(pos+downwind*spacing*.64);
	float crest=smoothstep(.018,.193,(rise+fall)/spacing);
	float lee=1.-.77*smoothstep(.057,.23,-rise/spacing);
	float mask=noise(start*.028);
	float density=(.34+.85*gust)*(.45+.78*crest)*lee*smoothstep(.14,.7,mask+.17*b);
	float opacity=visible*envelope*density*(.09+.062*a);
	// Only dry, open sand lifts.
	Land land=land_at(pos);
	opacity*=smoothstep(.25,.85,land.soft.x)*(1.-smoothstep(.15,.45,textureLod(island_state,coarse_uv(pos),0.).r))*smoothstep(1.1,2.4,h)*(1.-smoothstep(.05,.4,drenched(pos,300.)));
	earth=linear_light(textureLod(island_tint,coarse_uv(pos),0.).rgb)/vec3(.62,.38,.17);
	// Project the span of a horizontal dust cloud onto its tangent.
	// This has finite width even looking directly into the wind.
	vec2 radial=pos-CAMERA_POSITION_WORLD.xz;
	vec2 right=vec2(radial.y,-radial.x)/max(.01,length(radial));
	float projection=dot(right,way);
	float width=sqrt(max(0.,.68+projection*projection*(1.07+2.79*b)));
	vec2 axis=right*width;
	vec2 p=pos+axis*spacing*(UV.x-.5);
	float span=length(p-patch_center);
	float floor_y=surface_at(p,land,offset(p),span);
	float lift=crest*(.034*spacing+.31*max(0.,h-floor_y))*(.7+f);
	float bow=noise(p*.63)*.33;
	float depth=(.13+.11*a+.081*crest)*spacing*(.72+f*.79);
	float storm=climate==3?1.:storm_veil(pos);
	if(storm>0.){
		opacity=mix(opacity,visible*envelope*(.43+.39*mask)*(.67+.44*b),storm);
		depth*=1.+1.25*storm;
		lift+=spacing*.217*bow*storm;
	}
	float y=floor_y+lift+depth*(.66+.26*bow-UV.y);
	VERTEX=vec3(p.x,y,p.y);
	lamp=vec2(skyline_sun(p,0.)*(1.-shade_at(VERTEX)),climate==3?0.:storm);
	puff=vec4(a,b,f,opacity);
}
void fragment(){
	vec2 t=UV*2.-1.;
	vec2 v=vec2(t.x*2.12,t.y*1.42-puff.z*1.36)+puff.xy*58.;
	float swirl=noise(v+vec2(0.,puff.z));
	float grit=noise(v*vec2(2.71,3.93)+swirl*2.);
	float fog=.55*swirl+.30*grit+.15*noise(v*8.+grit*1.14);
	float veil=smoothstep(.0,.97,1.-dot(t,t))*smoothstep(.15,.81,fog);
	float z=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	float soft=smoothstep(0.,.36,VERTEX.z-view.z/view.w);
	ALBEDO=mix(vec3(.32,.22,.15),vec3(1.62,1.128,.611),clamp(lamp.x,0.,1.))*(.87+.33*fog)*earth;
	ALBEDO*=mix(vec3(1.),vec3(.60,.50,.39),clamp(lamp.y,0.,1.));
	if(climate==1) ALBEDO*=vec3(1.,.47,.26);
	if(climate==2) ALBEDO*=vec3(.022,.051,.146);
	if(climate>=4) ALBEDO*=mix(mix(vec3(1.),vec3(1.,.47,.26),evening.x),vec3(.022,.051,.146),evening.y);
	if(climate==3) ALBEDO=mix(vec3(.29,.135,.044),vec3(.93,.575,.277),fog);
	ALPHA=clamp(veil*puff.w*soft*smoothstep(.2,2.5,-VERTEX.z),0.,1.);
}
