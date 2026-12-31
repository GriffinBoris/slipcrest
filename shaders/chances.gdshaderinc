// Four chances from 0 to 1 for anything that has a number.
vec4 chances(float n){
	vec4 p=fract(n*vec4(.1031,.1030,.0973,.1099));
	p+=dot(p,p.wzxy+33.33);
	return fract((p.xxyz+p.yzzw)*p.zywx);
}
