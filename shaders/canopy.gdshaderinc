// The trees around the rider, seen from above. See ForestView.cs.
uniform sampler2D canopy : repeat_disable, filter_linear;
uniform vec3 canopy_window;

// The two channels contain root and sky occlusion and the density
// viewed from above. Blend the projected crown into the last detailed
// shadow cascade. A pair of samples spans the alder and taller pine.
vec2 woodland_light(vec2 p, float fade, float mottling){
	vec2 uv=(p-canopy_window.xy)*canopy_window.z;
	float edge=max(abs(uv.x-.5),abs(uv.y-.5));
	if(edge>=.5 || canopy_window.z==0.)return vec2(0.);
	float alpha=1.-smoothstep(.321,.491,edge);
	float sky=textureLod(canopy,uv,0.).r;
	float sunlight=0.;
	if(fade>0.){
		vec2 ray=key_ray.xz*(canopy_window.z/max(.28,key_ray.y));
		float lower=textureLod(canopy,uv+ray*5.7,0.).g;
		float upper=textureLod(canopy,uv+ray*10.2,0.).g;
		sunlight=max(lower,upper)*(.72+.43*mottling)*fade;
	}
	return vec2(sky,sunlight)*alpha;
}
