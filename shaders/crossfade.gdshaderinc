// Two forms of one plant share the pixels of a short band. Each pixel belongs to
// exactly one of them, so nothing pops and neither form is ever see-through.
float screen_door(vec2 at){
	return fract(52.9829189*fract(dot(floor(at),vec2(.06711056,.00583715))));
}
// Tree shadows change to the card earlier than the tree itself. A leaf that far
// away is smaller than a texel of the shadow map.
const float SHADOW_SHARE=.32;
// How far the far form has taken over from the mesh, d metres from the camera.
float handover(float d,float taken){
	return smoothstep(taken*.84,taken,d);
}
