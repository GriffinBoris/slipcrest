// Desert sand is stained with iron. Towards the sea it gives way to washed
// quartz and shell, which is paler and far less orange.
vec3 shore_sand(float z){
	return mix(vec3(.97,1.21,1.58),vec3(1.),smoothstep(-2580.,-2010.,z));
}
