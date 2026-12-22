shader_type spatial;
render_mode cull_disabled;
uniform sampler2D surface_pattern: repeat_enable, filter_linear_mipmap;
uniform float phase;
uniform float pressure;
varying vec2 q;
void vertex(){
	q=VERTEX.xz;
}
void fragment(){
	float r=length(q-vec2(1.72,0.));
	vec2 n=texture(surface_pattern,q*.64+vec2(phase*.041,0.)).rg-.5;
	n+=.7*(texture(surface_pattern,q*1.22-vec2(0.,phase*.05)).gr-.5);
	vec2 spray=normalize(q-vec2(1.72,.0)+vec2(.0001))*cos(r*47.-phase*11.)*exp(-1.3*r);
	NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(.18*n.x+.13*spray.x*pressure,1.,.18*n.y+.13*spray.y*pressure));
	float rim=max(smoothstep(2.03,2.37,abs(q.x)),smoothstep(.36,.57,abs(q.y)));
	ALBEDO=mix(vec3(.038,.142,.132),vec3(.141,.193,.129),rim)+vec3(.54,.57,.5)*pressure*(1.-smoothstep(.04,.25,r+.07*n.x));
	ROUGHNESS=.092+.26*rim;
	SPECULAR=.85;
}
