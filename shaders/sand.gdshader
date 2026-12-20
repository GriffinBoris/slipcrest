shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx, world_vertex_coords;
uniform sampler2D height_tex : repeat_enable, filter_linear;
uniform sampler2D cuts : repeat_disable, filter_linear;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D sand_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 corner;
varying vec3 wp;
varying float groove;

float base(vec2 p){
	return textureLod(height_tex,(p+1.)/6144.,0.).r*204.796875-96.;
}
float offset(vec2 p){
	vec2 uv=(p-corner+0.0390625)*.01;
	float border=max(abs(uv.x-.5),abs(uv.y-.5));
	return (textureLod(cuts,uv,0.).r*255.-128.)*.00125*(1.-smoothstep(.32,.42,border));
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
	vec2 e=vec2(max(1.25,step_size*.82),0.);
	vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);
	wp=vec3(p.x,h,p.y);
	VERTEX=wp;
	NORMAL=normalize(vec3(slope.x,1.,slope.y));
	TANGENT=normalize(vec3(1.,-slope.x,0.));
	BINORMAL=normalize(cross(NORMAL,TANGENT));
}

void fragment(){
	vec2 p=wp.xz;
	float dist=distance(CAMERA_POSITION_WORLD,wp);
	float fine=1.-smoothstep(8.,45.,dist);
	// Crosswind capillaries over scanned grains. Fade wavelengths before aliasing.
	vec2 q=vec2(dot(p,vec2(.948,.318)),dot(p,vec2(-.318,.948)));
	vec3 g=texture(grain,p*.53).rgb;
	float noise=texture(grain,q*.036).r;
	float phase=q.y*31.5+2.4*sin(q.x*1.41+sin(q.y*.75))+.65*sin(q.x*3.3+q.y*1.62)+noise*4.5;
	float rib=(sin(phase)+.31*sin(phase*2.3))*fine;
	vec2 slope=vec2(0.);
	float local_cut=groove; if(dist<54.){
		vec2 d=vec2(.062,0.);
		slope=vec2(offset(p-d.xy)-offset(p+d.xy),offset(p-d.yx)-offset(p+d.yx))/.124;
		local_cut=offset(p);
	}
	float trench=clamp(-local_cut*28.,0.,1.);
	float ridge=clamp(local_cut*50.,0.,1.);
	vec3 n=texture(sand_normal,p*.72).rgb*2.-1.;
	vec2 bump=n.xy*.295*fine+vec2(-.318,.948)*(rib*.088)*(1.-trench);
	bump+=slope;
	NORMAL=normalize(NORMAL+TANGENT*bump.x-BINORMAL*bump.y);
	vec3 sand=mix(vec3(.39,.143,.047),vec3(.86,.439,.164),clamp(.39+noise*.69+wp.y*.0036,0.,1.));
	float grit=mix(1.,clamp(.68+g.r*1.45,.58,1.47),fine);
	float fleck=pow(max(0.,n.g*.71+n.r*.52),7.)*fine;
	ALBEDO=sand*grit*(1.+.086*rib-.299*trench+.14*ridge);
	ROUGHNESS=.845-.11*ridge-.22*fleck;
	SPECULAR=.28;
	AO=1.-trench*.32;
	EMISSION=vec3(1.,.94,.78)*fleck*.45;
}
