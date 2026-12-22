shader_type spatial;
render_mode cull_disabled;
uniform vec4 gust;
void vertex(){
	float t=max(0.,VERTEX.z/2.95);
	float a=gust.w*3.1-7.*t+MODEL_MATRIX[3].x*.51;
	VERTEX.x+=t*.31*sin(a)+t*t*.081*cos(2.3*a);
	VERTEX.y+=t*(.22*cos(a*1.17)-t*(1.43-.99*gust.z));
}
void fragment(){
	if(!FRONT_FACING)NORMAL=-NORMAL;
	ALBEDO=pow(COLOR.rgb,vec3(2.2));
	ROUGHNESS=.79;
	BACKLIGHT=ALBEDO*.49;
}
