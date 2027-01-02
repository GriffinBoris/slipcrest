// How far the cloud of a shower covers the riders. What lies under it mirrors a grey sky and takes its
// light from there. The eye sees the real cloud instead, see downpour.gdshader.
uniform float overcast;
vec3 overcast_over(vec3 clear,float alt,vec3 light){
	vec3 grey=mix(vec3(.40,.45,.50),vec3(.13,.155,.185),smoothstep(0.,.75,alt));
	return mix(clear,light*mix(vec3(.10,.095,.085),grey,smoothstep(-.12,.02,alt)),overcast);
}
