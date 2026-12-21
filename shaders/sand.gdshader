shader_type spatial;
render_mode cull_back, world_vertex_coords;
// The data fields are measured in metres. Albedo, grain and wind relief are
// functions of world coordinates. No ground material is repeated over the mesh.
uniform sampler2D height_tex : repeat_enable, filter_linear;
uniform sampler2D weather : repeat_enable, filter_linear;
uniform sampler2D horizon_tex : repeat_enable, filter_linear;
uniform sampler2D cuts : repeat_disable, filter_linear;
uniform vec2 phase;
uniform vec2 corner;
varying vec3 wp;
varying float groove;
varying float shadow;
varying float strength;

vec3 weather_at(vec2 p){
	return textureLod(weather,(p+32.)/16384.,0.).xyz;
}
float base(vec2 p){
	vec3 delta=weather_at(p);
	return textureLod(height_tex,(p+delta.xy+2.)/16384.,0.).r*511.9921875-128.+delta.z;
}
float offset(vec2 p){
	vec2 uv=(p-corner+0.0390625)/80.;
	float border=max(abs(uv.x-.5),abs(uv.y-.5));
	return textureLod(cuts,uv,0.).r*(1.-smoothstep(.33,.475,border));
}

// An integer hash stays stable across the many kilometres of moving clipmap.
float grain(vec2 i){
	uvec2 v=uvec2(ivec2(i));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	n=((n>>13u)^n)*3266489917u;
	return float((n>>16u)^n)*2.3283064e-10;
}
float noise(vec2 p){
	vec2 i=floor(p);
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(grain(i),grain(i+vec2(1.,0.)),f.x),
	           mix(grain(i+vec2(0.,1.)),grain(i+vec2(1.)),f.x),f.y);
}
const vec2 across=vec2(.934,.357);
const vec2 downwind=vec2(-.357,.934);
vec2 wind(vec2 p){
	return vec2(dot(p,across),dot(p,downwind))+phase;
}
// The two fronts interfere. Their crests fork, merge and stretch around
// wind shadows. Each front has a steeper leeward edge and a smooth toe.
vec3 ripples(vec2 q){
	float spiral=noise(q*vec2(.25,.15));
	float roll=noise(q*vec2(.097,.133));
	float swash=noise(q*vec2(.61,.92));
	float curl=.25*sin(q.x*.92+swash*2.7+q.y*.3);
	float bend=.81*(spiral-.5)+1.72*(roll-.5)+.146*(swash-.5);
	float bed=q.y+bend+curl;
	float edge=noise(q*vec2(.314,.763)+vec2(spiral,roll));
	// A sweep of wind removes fine ripples in narrow channels and in
	// broader scoured patches. The two wind trains differ in frequency.
	float channel=smoothstep(.19,.52,.56*edge+.25*spiral+.19*roll);
	float scoured=smoothstep(.14,.45,roll+.18*(swash-.5));
	vec2 crests=vec2(bed*16.11+q.x*.53,bed*23.82-q.x*1.08+sin(q.y*.27+q.x*.69)*2.91);
	return vec3(crests,channel*scoured);
}
vec2 shape(vec2 wave){
	return sin(wave)-.16*sin(wave*2.);
}

void vertex(){
	vec2 c=MODEL_MATRIX[3].xz;
	float step_size=VERTEX.y;
	vec2 rel=VERTEX.xz-c;
	float edge=max(abs(rel.x),abs(rel.y))/step_size;
	vec2 a=floor(c/step_size)*step_size+rel;
	float big=step_size*2.;
	vec2 b=(floor(c/big)+floor(rel/big+.5))*big;
	vec2 p=mix(a,b,smoothstep(52.,71.,edge));
	groove=offset(p);
	vec3 delta=weather_at(p);
	vec2 uv=(p+delta.xy+2.)/16384.;
	float h=textureLod(height_tex,uv,0.).r*511.9921875-128.+delta.z+groove;
	// Increase the shading footprint continuously at range. Sampling only
	// on the clipmap steps reveals changes of resolution on long slopes.
	float radius=clamp(distance(c,p)*.016,2.15,54.);
	vec2 e=vec2(max(radius,step_size*.53),0.);
	vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);
	shadow=textureLod(horizon_tex,uv,0.).r;
	// Restrict the finest relief to where vertices can sample it. The normal
	// function continues gradually outward until the projected spacing is tiny.
	strength=1.-smoothstep(.24,.69,length(slope));
	if(step_size<.3){
		vec3 wave=ripples(wind(p));
		h+=dot(shape(wave.xy),vec2(.0078,.0043))*strength*wave.z*
		   (1.-smoothstep(.001,.021,abs(groove)))*(1.-smoothstep(3.5,8.,distance(p,c)));
	}
	wp=vec3(p.x,h,p.y);
	VERTEX=wp;
	NORMAL=normalize(vec3(slope.x,1.,slope.y));
	TANGENT=normalize(vec3(1.,-slope.x,0.));
	BINORMAL=normalize(cross(NORMAL,TANGENT));
}

void fragment(){
	vec2 p=wp.xz;
	vec2 q=wind(p);
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	float footprint=max(length(dFdx(p)),length(dFdy(p)));
	float coarse=1.-smoothstep(.017,.098,footprint);
	float fine=1.-smoothstep(.005,.034,footprint);
	vec2 slope=vec2(0.);
	float cut=groove;
	if(dist<59.){
		vec2 d=vec2(.049,0.);
		slope=vec2(offset(p-d.xy)-offset(p+d.xy),offset(p-d.yx)-offset(p+d.yx))/.098;
		cut=offset(p);
	}
	float trench=smoothstep(.002,.051,-cut);
	float bank=smoothstep(.003,.055,cut);
	float clean=1.-smoothstep(.001,.021,abs(cut));
	vec2 bump=slope*.97;
	// Only wide, irregular mineral deposits survive in the far field.
	// Rotate and bend their coordinates independently of the ripples.
	vec2 stone=vec2(.78*q.x+.626*q.y,.78*q.y-.626*q.x);
	float wash=noise(stone*.0021);
	vec2 drift=vec2(wash-.5,noise(q*.0031)-.5);
	float iron=noise(q*.0077+drift*1.7);
	float detail=(1.-smoothstep(32.,150.,dist))*(1.-smoothstep(.10,.77,footprint));
	float streak=0.;
	float band=.5;
	float patch=0.;
	if(detail>0.){
		vec2 local=q+drift*13.;
		band=noise(local*vec2(.046,.137)+wash*11.);
		streak=noise(local*vec2(.157,.376)+band*1.71)-.5;
		float lamina=noise(local*vec2(.051,.41)+vec2(iron*8.,band*1.84))-.5;
		float crest=noise(local*vec2(.41,.083)+band)-.5;
		patch=mix(crest,lamina,strength)*detail;
	}
	float lightness=clamp(.394+(wash-.5)*.29+(iron-.5)*.178+patch*.102+wp.y*.00129,0.,1.);
	vec3 sand=mix(vec3(.448,.192,.069),vec3(.913,.604,.302),lightness);
	float grain_tint=1.+patch*.08+detail*((band-.5)*.132+streak*.078);
	float sparkle=0.;
	if(coarse>0.){
		vec3 field=ripples(q);
		vec2 wave=field.xy;
		float disturbance=field.z*coarse*clean*strength*(.51+.81*band);
		vec2 weights=vec2(.0078,.0043)*disturbance;
		vec2 dw=cos(wave)-.32*cos(wave*2.);
		bump-=(downwind+across*(streak*.34+.098*sin(q.x*.92+q.y*.3)))*dot(dw*weights,vec2(16.11,23.82))+
		      across*dot(dw*weights,vec2(.53,-1.08));
		grain_tint+=dot(shape(wave),weights)*5.66;
	}
	if(coarse>0.){
		// Small clumps, sub-pebble grains and the occasional sun glint.
		float clump=noise(q*vec2(16.,22.)+streak*2.)-.5;
		float fleck=noise(q*64.)-.5;
		float quartz=noise(q*114.+vec2(3.,7.))-.5;
		vec2 grit=vec2(fleck,quartz);
		bump+=coarse*vec2(clump,-clump)*.068+fine*grit*.254;
		grain_tint+=coarse*clump*.19+fine*(fleck*.24+quartz*.12);
		sparkle=fine*smoothstep(.345,.5,quartz)*smoothstep(.16,.31,fleck);
	}
	NORMAL=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
	ALBEDO=sand*grain_tint*(1.-.173*trench+.063*bank);
	ROUGHNESS=.858-.033*bank-.07*trench-.37*sparkle;
	SPECULAR=.228;
	AO=1.-trench*.25;
	EMISSION=vec3(1.,.925,.73)*sparkle*.61;
}

void light(){
	float visibility=(1.-smoothstep(.022,.59,shadow))*ATTENUATION;
	float cosine=max(0.,dot(NORMAL,LIGHT));
	float retro=pow(max(0.,dot(LIGHT,VIEW)),6.);
	float edge=pow(1.-max(0.,dot(NORMAL,VIEW)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(visibility/PI)*cosine*(1.+.18*retro+.17*edge);
	float spec=pow(max(dot(normalize(VIEW+LIGHT),NORMAL),0.),36.);
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*(.009*spec+.014*edge)*cosine;
}
