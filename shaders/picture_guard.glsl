#[compute]
#version 450
// Runs over the finished picture before glow and bounced light read it. A pixel that is no
// number, or a glint far brighter than the sun in the sky, would come out of both as a white
// spot many times its size. Only such pixels are written.
layout(local_size_x=8,local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform image2D picture;

const float MOST=16.;   // As bright as sky.gdshader ever gets

// Ask for the bits. A driver may take for granted that every value is a number.
bool lost(vec3 c){ return any(greaterThanEqual(floatBitsToUint(c)&0x7fffffffu,uvec3(0x7f800000u))); }
vec3 held(vec3 c){
	c=max(c,vec3(0.));
	return c*min(1.,MOST/max(MOST,max(c.r,max(c.g,c.b))));
}

void main(){
	ivec2 at=ivec2(gl_GlobalInvocationID.xy),size=imageSize(picture);
	if(any(greaterThanEqual(at,size)))return;
	vec3 c=imageLoad(picture,at).rgb;
	bool gone=lost(c);
	if(!gone && min(c.r,min(c.g,c.b))>=0. && max(c.r,max(c.g,c.b))<=MOST)return;
	if(gone){
		// What the pixels around it show.
		vec4 sum=vec4(0.);
		for(int i=0;i<25;i++){
			vec3 near=imageLoad(picture,clamp(at+ivec2(i%5,i/5)-2,ivec2(0),size-1)).rgb;
			if(!lost(near))sum+=vec4(held(near),1.);
		}
		c=sum.rgb/max(1.,sum.w);
	}
	imageStore(picture,at,vec4(held(c),1.));
}
