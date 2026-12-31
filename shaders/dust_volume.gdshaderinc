// One cloud of dust as a card that faces the eye. Both views and the light's shadow
// view see the same clouds. Custom data: a chance, a second one, its age from 0 to 1
// and its optical depth.
varying vec4 seed;
varying vec2 diameter;
mat4 face_eye(mat4 model,mat4 view){
	return mat4(vec4(length(model[0].xyz),0.,0.,0.),vec4(0.,length(model[1].xyz),0.,0.),vec4(0.,0.,1.,0.),view*model[3]);
}
