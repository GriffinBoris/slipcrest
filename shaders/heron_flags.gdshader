shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/clouds.gdshaderinc"

// Stored wind travel at the displayed simulation tick, including replay.
uniform vec4 advection;
varying vec3 world;

void vertex(){
	if(COLOR.g > .9){
		float u = UV.x;
		float v = UV.y;
		float side = COLOR.b*2.-1.;
		float gust = clamp(advection.z*.082,0.,1.);
		float t = advection.x*.94 + .31*advection.y;
		float phase = dot(VERTEX.xz,vec2(.17,.071)) - t;
		float fold = sin(phase + u*5.2 + v*2.2);
		float ripple = sin(phase*1.75 + u*8.4 - v*4.1);
		float flutter = (.15*fold + .043*ripple)*(.62+.38*gust)*advection.w;
		// The edge at u=0 is sewn to the rigid post. Contract the projected
		// width when wind bows the fabric, keeping the stripe width legible.
		float bow = .28 + .17*gust + flutter;
		VERTEX.z += u*bow;
		VERTEX.x -= side*u*(.32*bow*bow + .022*abs(fold)*advection.w);
		VERTEX.y += u*(-.052+.033*ripple*advection.w);
	}
	world = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

float coverage(float distance_to_edge){
	float pixel = max(fwidth(distance_to_edge),.0001);
	return smoothstep(-.5*pixel,.5*pixel,distance_to_edge);
}

void fragment(){
	vec3 ink = vec3(.009,.022,.036);
	vec3 white = vec3(.98,.94,.80);
	bool finish = COLOR.r>.8;
	bool ford = COLOR.r<.2;
	vec3 paint = finish ? white : ford ? vec3(.006,.58,.98) : vec3(1.,.112,.012);
	vec3 face = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	NORMAL = face*sign(dot(face,VIEW));
	float light = .0;
	if(COLOR.g>.9){
		vec2 p = UV;
		float edge = min(min(p.x,1.-p.x),min(p.y,1.-p.y)*3.);
		float border = coverage(edge-.047);
		vec3 dye;
		if(finish){
			vec2 sheet = p*vec2(4.,12.);
			vec2 f = sin(sheet*PI);
			float check = coverage(f.x*f.y);
			dye = mix(ink,white,check);
		}else{
			// Round breaking crests on the ford, sharp ridges on the bank.
			float shape = ford ? .044*sin(p.x*6.28318) : .118*(1.-abs(p.x*2.-1.));
			float band = (p.y - shape - .20)*3.85;
			float motif = coverage(.122-abs(fract(band+.5)-.5))*coverage(.45-abs(p.y-.5));
			float tip = coverage(p.y-.905);
			dye = mix(paint,mix(ink,white,tip),max(motif,tip));
		}
		float thread = .5+.5*sin(2.*PI*p.x*100.);
		dye *= 1.-.048*thread*(1.-smoothstep(.002,.008,fwidth(p.x)));
		paint = mix(ink,dye,border);
		light = .23;
		ROUGHNESS = .86;
	}else if(COLOR.g>.4){
		paint = white;
		light = .14;
		ROUGHNESS = .43;
	}else if(COLOR.g>.15){
		paint *= .62+.35*UV.y;
		ROUGHNESS = .76;
	}else{
		paint = ink;
		METALLIC = .54;
		ROUGHNESS = .48;
	}
	ALBEDO = paint*open_shade(world);
	EMISSION = paint*light;
}
