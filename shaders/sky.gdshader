shader_type sky;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float bearing = .785398;
void sky(){
	vec3 dir=EYEDIR;
	float phi=atan(dir.x,dir.z);
	float alt=asin(dir.y);
	vec2 uv=vec2(.60+(phi-bearing)/TAU,.5-alt/PI);
	vec3 env=texture(clouds,uv).rgb;
	vec3 sun_dir=normalize(vec3(1.,.608,1.));
	float chord=length(dir-sun_dir);
	float glow=exp(-chord*3.2);
	vec3 warm=vec3(1.,.674,.345);
	vec3 haze=mix(vec3(.774,.683,.583),warm*1.79,glow);
	vec3 col=mix(haze,env*vec3(.53,.847,1.27),smoothstep(-.083,.355,alt));
	col+=warm*(.18*glow+1.75*exp(-chord*22.)+14.*(1.-smoothstep(.004,.0062,chord)));
	COLOR=mix(vec3(.40,.215,.112),min(col,vec3(16.)),smoothstep(-.31,-.045,alt));
}
