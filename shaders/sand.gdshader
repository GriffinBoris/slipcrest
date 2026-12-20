shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx, world_vertex_coords;
uniform sampler2D height_tex : repeat_enable, filter_linear;
uniform sampler2D horizon_tex : repeat_enable, filter_linear;
uniform sampler2D cuts : repeat_disable, filter_linear;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D sand_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D wind_height : repeat_enable, filter_linear_mipmap;
uniform vec2 corner;
varying vec3 wp;
varying float groove;
varying vec2 wind;
varying float shadow;
varying float strength;

float base(vec2 p){
	return textureLod(height_tex,(p+2.)/16384.,0.).r*511.9921875-128.;
}
float offset(vec2 p){
	vec2 uv=(p-corner+0.0390625)/80.;
	float border=max(abs(uv.x-.5),abs(uv.y-.5));
	return textureLod(cuts,uv,0.).r*(1.-smoothstep(.32,.46,border));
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
	float h=base(p)+groove;
	vec2 e=vec2(max(2.2,step_size*.57),0.);
	vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);
	shadow=textureLod(horizon_tex,(p+2.)/16384.,0.).r;
	// Wind bends around shoulders, leaving the steepest avalanche faces bare.
	strength=1.-smoothstep(.29,.65,length(slope));
	vec2 q=vec2(dot(p,vec2(.938,.347)),dot(p,vec2(-.347,.938)));
	wind=q*vec2(.149,.31)+vec2(.15*sin(q.y*.41),.054*sin(q.x*.49)+.09*cos(q.y*.28));
	float detail=textureLod(wind_height,wind,0.).r;
	h+=(detail-.45)*.015*strength*(1.-smoothstep(.0,.03,abs(groove)))*(1.-smoothstep(3.,15.,length(rel)));
	wp=vec3(p.x,h,p.y);
	VERTEX=wp;
	NORMAL=normalize(vec3(slope.x,1.,slope.y));
	TANGENT=normalize(vec3(1.,-slope.x,0.));
	BINORMAL=normalize(cross(NORMAL,TANGENT));
}

void fragment(){
	vec2 p=wp.xz;
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	float close=1.-smoothstep(5.,25.,dist);
	float fine=1.-smoothstep(12.,75.,dist);
	vec3 g=texture(grain,p*.59).rgb;
	float mineral=texture(grain,p*.0032).r;
	float streak=texture(grain,p*vec2(.012,.031)).r;
	vec2 slope=vec2(0.);
	float cut=groove;
	if(dist<54.){
		vec2 d=vec2(.052,0.);
		slope=vec2(offset(p-d.xy)-offset(p+d.xy),offset(p-d.yx)-offset(p+d.yx))/.104;
		cut=offset(p);
	}
	float trench=smoothstep(.001,.065,-cut);
	float ridge=smoothstep(.001,.06,cut);
	float clean=1.-smoothstep(.002,.027,abs(cut));
	vec3 n=texture(sand_normal,p*.74).rgb*2.-1.;
	vec2 wave=texture(ripples,wind).xy*2.-1.;
	float rib=texture(wind_height,wind).r;
	float blend=fine*strength*clean;
	vec2 bump=n.xy*(.227*close+.025*fine);
	bump+=vec2(.938*wave.x-.347*wave.y,.347*wave.x+.938*wave.y)*.296*blend;
	bump+=slope*.94;
	NORMAL=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
	// Hot, iron-rich slip faces and paler crests. Ambient skylight remains in shadow.
	float tint=clamp(.115+mineral*.96+streak*.36+wp.y*.0014,0.,1.);
	vec3 sand=mix(vec3(.48,.193,.066),vec3(.908,.575,.268),tint);
	float grit=mix(1.,clamp(.825+g.r*.74,.79,1.3),close);
	float occlusion=smoothstep(.008,.29,shadow);
	float fleck=pow(max(0.,n.g*.71+n.r*.52),9.)*close;
	ALBEDO=sand*grit*(1.+.21*(rib-.48)*blend-.204*trench+.095*ridge);
	ROUGHNESS=.831-.035*ridge-.081*trench-.21*fleck;
	SPECULAR=.246;
	AO=1.-trench*.23;
	EMISSION=vec3(1.,.93,.76)*fleck*.48+vec3(.014,.011,.012)*occlusion;
}
void light(){
	float visibility=(1.-smoothstep(.012,.38,shadow))*ATTENUATION;
	float cosine=max(0.,dot(NORMAL,LIGHT));
	float retro=pow(max(0.,dot(LIGHT,VIEW)),6.);
	float edge=pow(1.-max(0.,dot(NORMAL,VIEW)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(visibility/PI)*cosine*(1.+.21*retro+.21*edge);
	float spec=pow(max(dot(normalize(VIEW+LIGHT),NORMAL),0.),38.);
	SPECULAR_LIGHT+=visibility*LIGHT_COLOR*(.009*spec+.015*edge)*cosine;
}
