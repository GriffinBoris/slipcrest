// Where rock stands in loose ground. Wind banks sand against a face, higher in
// some places than others, and leaves a dusting above it. X is the bank itself
// and Y the dust. `over` is the height above the bed, in metres.
vec2 footing(vec2 at,float over,float reach,float grit){
	float drift=texture(cloud_cells,at*.047).r;
	float small=texture(cloud_cells,at*.31+.4).r;
	float bank=reach*(.16+1.15*smoothstep(.34,.70,.72*drift+.28*small));
	float ragged=over+bank*.42*(grit-.5);
	return vec2(1.-smoothstep(.12*bank,bank,ragged),1.-smoothstep(.4*bank,2.6*bank+.15,ragged));
}
// The bank leans on the rock at about the angle of repose. It lies flat where
// it runs out, so the light does not change across the line of contact.
vec3 bank_normal(vec3 face,float cover){
	return normalize(mix(face,vec3(0.,1.,0.)+.55*face*(1.-cover),cover));
}
