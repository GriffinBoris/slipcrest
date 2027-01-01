// A soft card that looks like a rolling cloud, of dust or of steam. Height, slope and open
// light of its folds come from the faces that tools/billow.py grows.
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D billow : repeat_enable,filter_linear_mipmap;

// How much of the cloud a point of its card holds, from 0 to 1. `p` runs from the middle to
// 1, up is positive. `big` and `small` are folds of two sizes with slopes around 0, and
// `wisp` is a finer noise around 0. Then its normal, and how much light gets into the crease.
float rolling(vec2 p,vec4 big,vec4 small,float wisp,out vec3 normal,out float crease){
	float whole=max(0.,1.-dot(p,p)),height=big.r+.40*(small.r-.66)+.9*wisp;
	normal=unit(vec3(p*.75-(big.yz*2.+small.yz*.7),.7),vec3(0.,0.,1.));
	// Little light gets down to its foot.
	crease=mix(.70,1.,big.a)*smoothstep(-1.5,.7,p.y+1.6*(height-.65));
	return whole*whole*smoothstep(.42,1.12,height+.35*whole);
}

// BACKLIGHT holds how much light gets through. What drifts around a lamp dims it before it
// gets far, so only the sun and the moon count.
void light(){
	if(LIGHT_IS_DIRECTIONAL){
		float wrap=max(0.,(dot(NORMAL,LIGHT)+.5)/1.5),through=pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
		DIFFUSE_LIGHT+=LIGHT_COLOR*((.12+.9*wrap*wrap+.9*through)/PI);
	}
}
