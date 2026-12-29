// Four two-metre shore strips share the height and horizon samplers with
// the eastern park and Sundial. Each strip has a column of overlap.
vec2 coast_uv(vec2 p){
	float x=mod(p.x*.5+4092.,8184.);
	float strip=floor(x/2046.);
	float row=clamp((p.y+3072.)*.5,0.,767.);
	return vec2(x-2046.*strip+1.5,4096.5+768.*strip+row)/vec2(2048.,7168.);
}
vec2 coast_material(vec4 sample_at){
	return vec2((sample_at.b*255.-128.)/127.,sample_at.a*512.-128.);
}
