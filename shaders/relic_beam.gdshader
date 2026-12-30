shader_type spatial;
render_mode unshaded,blend_add,cull_back,depth_draw_never,shadows_disabled,fog_disabled;
// Light of the lighthouse in the damp air. V is the distance from the lens in
// metres. A beam seen along its axis is brightest, and its edge has no line.
uniform float dusk;

void fragment(){
	float facing=abs(dot(NORMAL,VIEW));
	float reach=exp(-UV.y*.011)*smoothstep(.5,3.,UV.y)*(1.-smoothstep(170.,228.,UV.y));
	float near=smoothstep(2.,14.,-VERTEX.z);
	ALBEDO=vec3(1.,.87,.64)*facing*facing*reach*near*dusk*.17;
}
