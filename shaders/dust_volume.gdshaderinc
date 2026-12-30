// Both eye views and the light's shadow view see the same puff radii
// and age. A negative phase identifies the dense stream from a driven tyre.
varying vec4 seed;
varying vec2 diameter;
#ifdef VIEW_DUST
varying vec3 weather;
varying vec3 soil;
varying vec3 earth;
#endif
void vertex(){
	seed=INSTANCE_CUSTOM;
	diameter=vec2(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz));
	mat4 mv=VIEW_MATRIX*MODEL_MATRIX;
	mv[0].xyz=vec3(diameter.x,0.,0.);
	mv[1].xyz=vec3(0.,diameter.y,0.);
	// Dense packets and sheets of water follow their projected velocity. Face-on, the
	// long axis foreshortens into the cross section of the stream.
	if(seed.y<0.||seed.y>1.5){
		vec2 projected=(mat3(VIEW_MATRIX)*MODEL_MATRIX[2].xyz).xy;
		float facing=length(projected);
		vec2 dir=facing<.001?vec2(1.,0.):projected/facing;
		mv[0].xy=dir*mix(diameter.y,diameter.x,facing);
		mv[1].xy=vec2(-dir.y,dir.x)*diameter.y;
	}
	mv[2].xyz=vec3(0.,0.,1.);
	bool culled=seed.w<=.0001;
#ifdef VIEW_DUST
	// Atmospheric illumination is coherent over an entire lobe. Sample
	// at its centre instead of tracing cloud cover for every fragment.
	weather=open_shade(MODEL_MATRIX[3].xyz);
	soil=soil_at(MODEL_MATRIX[3].xz);
	earth=dust_at(MODEL_MATRIX[3].xz);
	// Fully faded volumes near the eye must not fill the screen.
	culled=culled || mv[3].z>-.85;
#endif
	if(culled){
		mv[3].xyz=vec3(0.,0.,1.);
		VERTEX=vec3(0.);
	}
	MODELVIEW_MATRIX=mv;
}
