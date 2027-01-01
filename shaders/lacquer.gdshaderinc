// Shared sprayed-panel optics. The pigment sits under a separate clear film:
// fine metal flake brightens it face on and lets it fall away towards the
// silhouette, while the film alone carries the crisp sky and dune line.
vec3 pigment_flop(vec3 colour,vec3 n,vec3 v,float flake){
	float facing=clamp(dot(n,v),0.,1.);
	// Keep the hue at full sun. A near-white channel washes out in the grade.
	vec3 deep=colour*mix(vec3(.60),vec3(.86),smoothstep(.0,.16,min(colour.r,min(colour.g,colour.b))));
	return deep*mix(1.,mix(.54,1.24,facing*facing),flake);
}
float film_roughness(float dust,float scuff){
	return clamp(.035+.055*scuff+.52*dust,.08,.8);
}
