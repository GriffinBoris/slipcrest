shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
// Dry sand in the air. Its grains are too fine to be seen one by one, so every triangle is a
// small cloud of them, which flies by the rule of the strip it belongs to and thins out as it
// opens. Many of them make the plume. None has a face or an edge, so it looks the same from
// every side and in every turn, and however many lie on top of each other, light comes through.
// VERTEX is a corner, UV.x the turn of the cloud when little is thrown and UV2.x a chance. See
// WheelSpray.Sheet.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// How much a litre of sand hides, and metres across the smallest grain that is drawn.
const float HIDES=10.,GRAIN=.0020;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 body_ball; // The machine, and how far it reaches
varying vec2 corner; // From the middle to 1
varying flat vec4 cloud; // How much it hides, metres from its middle to its rim, metres in a pixel and a chance
varying flat vec4 pigment; // The colour, and how thin the plume is around it

void vertex(){
	vec4 soil=quarters(INSTANCE_CUSTOM.y);
	vec3 coat=coating(INSTANCE_CUSTOM.w),lugs=passing(MODEL_MATRIX[3].y);
	vec2 amount=ends(COLOR.w)*MOST;
	float fine=1.-coarse(soil.x);
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// It leaves up to a strip early or late, so no strip shows, and the clouds of a strip share out
	// the throw evenly among them, or it would tear into tufts.
	float k=fract(UV2.x*7.236+r.x*.25+s.w)*3.-1.,lot=fract(from.x*2.3+from.z*4.1+UV2.x*1.618*ceil(1./UV2.y)),age=MODEL_MATRIX[3].x-k*lugs.x,mass=fine*mix(amount.x,amount.y,clamp(k,0.,1.)),many=1.-exp(-.6*mass);
	// Some of it falls out of the air early and a little stays to the end.
	float lasts=.55+1.5*s.y*s.y;
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	if(UV.x<many && age>.0 && age<lasts){
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,high=mix(lot,lot*lot,.35),side=(r.z+r.w-1.)*1.15;
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,clamp(k,0.,1.))*(1.+.20*(s.x+s.z-1.));
		vec2 open=opening(INSTANCE_CUSTOM.x).yz;
		vec3 p=fly(mix(from,to,k),kick,left,open,coat.z,age,high,side,0.),heart=fly(mix(from,to,k),kick,left,open,coat.z,age,.45,0.,0.);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,eye=p-CAMERA_POSITION_WORLD;
		// The harder it was thrown, the sooner it flies apart.
		float wide=(.07+.18*coat.z+min(age,1.)*(.12+.026*length(kick))*(.6+.9*r.y))*pow(22.*UV2.y,.35);
		// As much sand in more and more air.
		float hides=HIDES*UV2.y*5.*(1.-exp(-mass/5.))*max(lugs.x,.004)/(many*wide*sqrt(wide));
		hides*=smoothstep(.0,.03,age)*(1.-smoothstep(.55,1.,age/lasts));
		// A tire that gets on slowly throws into the same air again and again.
		hides*=mix(.5,1.,smoothstep(4.,16.,distance(from,to)/max(lugs.x,.004)));
		// An eye that follows the machine looks through its plume at the way ahead, and every eye
		// at the machine.
		float behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),unit(eye.xz,vec2(0.,1.))));
		vec2 angle=seen.xy/max(.05,-seen.z);
		hides*=1.-.80*behind*smoothstep(-.24,.02,angle.y)*(1.-smoothstep(.08,.40,abs(angle.x)))*(1.-smoothstep(7.,11.,-seen.z));
		vec3 rider=(VIEW_MATRIX*vec4(body_ball.xyz,1.)).xyz;
		float off=length(seen.xy*(rider.z/min(seen.z,-.05))-rider.xy)/max(.1,body_ball.w);
		hides*=1.-.94*smoothstep(1.7,.9,off)*smoothstep(-.6,.5,seen.z-rider.z);
		// And an eye inside the plume looks out of it.
		hides*=smoothstep(.6,3.6,-seen.z);
		if(hides>.006 && seen.z<-.4){
			cloud=vec4(min(hides,mix(1.1,.22,smoothstep(.0,.20,age))),wide,-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),fract(id*.731));
			// The side of the throw that is turned to the sun is bright and the other lies in its
			// shade, and so does what is still packed at its foot.
			float sunny=clamp(.55+.75*dot(p-heart,key_ray)/(.15+.11*length(kick)*age),0.,1.)*smoothstep(-.35,.45,high+1.6*age);
			pigment=vec4(unpack(INSTANCE_CUSTOM.z)*mix(vec3(.72,.66,.58),vec3(1.10,1.09,1.07),sunny)*open_shade(p),exp(-.9*hides)*sunny);
			// It is drawn out a little along its flight.
			vec3 way=mat3(VIEW_MATRIX)*launch(kick,left,open,high,side);
			vec2 along=unit(vec3(way.xy,0.),vec3(1.,0.,0.)).xy,put=corner*wide*mix(vec2(1.35,.9),vec2(1.15,.95),smoothstep(.1,.5,age));
			VERTEX=seen+vec3(along*put.x+vec2(-along.y,along.x)*put.y,0.);
		}
	}
	NORMAL=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
}

void fragment(){
	float rim=dot(corner,corner);
	if(rim>1.) discard;
	vec2 at=corner*cloud.y+cloud.w*vec2(17.,31.);
	float fall=(1.-rim)*(1.-rim),large=field(at*vec2(.45,.8)),small=field(at*vec2(1.5,2.7)+.37);
	float hides=cloud.x*fall*1.9*smoothstep(.15,.85,.55*large+.45*small+.25*fall);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	hides*=clamp((VERTEX.z-behind.z/behind.w)/(.25*cloud.y+.02),0.,1.);
	if(hides<.003) discard;
	// Grains among their own dust. Where many clouds lie on top of each other they close to an
	// even haze, and at the edge of the plume each stands alone.
	float c=chance(floor(corner*cloud.y/max(GRAIN,1.2*cloud.z))+floor(cloud.w*977.)),lone=step(c,.20);
	ALPHA=1.-exp(-hides*mix(.30,3.8,lone));
	ALBEDO=pigment.rgb*mix(1.,mix(.92,1.18,fract(c*313.)),lone);
	BACKLIGHT=vec3(pigment.a);
	ROUGHNESS=1.;
	SPECULAR=0.;
}

void light(){
	// Sand in the air hands the light on from grain to grain, and glows before a low sun.
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
	float reach=LIGHT_IS_DIRECTIONAL ? .08+.92*mix(ATTENUATION,sqrt(max(0.,ATTENUATION)),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*((.58+.9*through)/PI)*reach;
}
