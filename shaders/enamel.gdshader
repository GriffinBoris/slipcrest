shader_type spatial;
render_mode cull_disabled;
uniform sampler2D ash: repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grit: repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 p;
varying vec3 n;
varying float y;
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=MODEL_NORMAL_MATRIX*NORMAL;
	y=VERTEX.y;
}
void fragment(){
	vec3 normal=FRONT_FACING?NORMAL:-NORMAL;
	vec2 uv=vec2(p.x*.91+p.z,p.y+.034*p.z);
	if(abs(n.y)>.74)uv=p.xz;
	vec3 base=pow(COLOR.rgb,vec3(2.2));
	float dust=texture(ash,uv*.53).r;
	float stain=texture(ash,uv*vec2(.43,.042)).g;
	float pit=texture(ash,uv*2.9).b;
	float rain=texture(grit,uv*vec2(1.7,.074)).r;
	float chip=clamp(.22*dust+.38*rain+.40*stain+.16*(pit-.52),0.,1.);
	float oxide=smoothstep(.53,.69,chip)*smoothstep(.048,.196,base.r);
	vec3 patina=mix(vec3(.11,.034,.012),vec3(.38,.127,.039),pit);
	base=mix(base,patina,oxide);
	float sand=(1.-smoothstep(.03,.79+.51*stain,y))*(.58+.54*dust);
	ALBEDO=mix(base*(.63+.37*pit+.26*dust+.25*stain),vec3(.42,.26,.145),.48*sand);
	ROUGHNESS=clamp(.40+.28*dust+.26*oxide+.24*sand,.28,.94);
	METALLIC=(1.-oxide)*.44*(1.-sand);
	float h=oxide*.0022+.0015*pit+.002*stain+.001*rain;
	vec3 u=dFdx(VERTEX), v=dFdy(VERTEX);
	vec3 r=cross(v,normal), s=cross(normal,u);
	float det=dot(u,r);
	NORMAL=normalize(normal-sign(det)*(dFdx(h)*r+dFdy(h)*s)/max(.0000001,abs(det)));
	AO=1.-.37*sand;
}
