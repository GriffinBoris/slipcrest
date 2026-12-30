shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/soil_tint.gdshaderinc"
#include "res://shaders/shore_sand.gdshaderinc"
#define VIEW_DUST
#include "res://shaders/dust_volume.gdshaderinc"

// How much light from behind gets through to the eye.
varying float thin;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;

// Curl and erode the same small pocket of fine material as it expands.
// Reuse the seamless weather turbulence field, at centimetre scale.
float turbulence(vec2 p){
	return texture(cloud_cells,p).r-.5;
}

// Thrown sand is not a gas. It leaves the tire as a sheet of grains that tears
// into strands along its flight, then into single grains at the ragged edge.
// The pattern is measured in metres, so a wide packet has more grains, not
// larger ones. Mips average the finest scale away before it can shimmer.
float thrown(vec2 p,float sticky,out float relief){
	vec2 metres=p*.5*diameter*(1.+1.3*sticky);
	vec2 q=vec2(metres.x*.31,metres.y)+seed.xy*vec2(7.3,5.1)+vec2(-.22,.04)*seed.z;
	float clump=turbulence(q*.83);
	float strand=turbulence(vec2(q.x*1.7,q.y*2.9)+.21*clump);
	float grains=turbulence(vec2(metres.x*2.2,metres.y*4.7)+seed.yx*3.7);
	float grit=turbulence(vec2(metres.x*5.1,metres.y*8.3)-seed.xy*2.3);
	relief=clump+.62*strand+mix(.46,.22,sticky)*grains+.24*grit;
	// A long tail feeds each packet into the next one in the stream.
	float r=dot(p*vec2(.93,1.),p*vec2(.93,1.));
	float body=exp(-2.35*r)*(1.-smoothstep(.62,1.,r));
	// Mud holds together in strings with clear gaps. Sand fades out as grain.
	float torn=smoothstep(mix(-.43,-.06,sticky)+.60*r,mix(.29,.09,sticky)+.42*r,relief);
	float speckle=mix(.40+1.55*max(0.,grains+.62*grit+.22),1.9,sticky);
	return body*torn*speckle;
}

// Water leaves the tire as a closed veil, streaked along its flight. Holes
// open in it as it thins out, and the drops drawn as grit take over.
float veil(vec2 p,out float relief){
	vec2 metres=p*.5*diameter;
	vec2 q=metres*vec2(.42,.9)+seed.xy*vec2(6.1,4.7);
	float fold=turbulence(q);
	float streak=turbulence(vec2(q.x*1.6,q.y*4.6)+.24*fold);
	float bead=turbulence(vec2(metres.x*3.1,metres.y*8.7)-seed.yx*2.9);
	relief=fold+.55*streak+.38*bead;
	float r=dot(p*vec2(.94,1.),p*vec2(.94,1.));
	float body=exp(-1.9*r)*(1.-smoothstep(.30,1.,r));
	float age=smoothstep(.15,.95,seed.z);
	float torn=smoothstep(mix(-.62,.02,age)+.38*r,mix(-.05,.24,age)+.34*r,relief);
	return body*torn*(.62+1.5*max(0.,streak+.6*bead+.12));
}

void fragment(){
	vec2 p=UV*2.-1.;
	float jet=1.-step(0.,seed.x);
	float packet=1.-step(0.,seed.y);
	float water=step(1.5,seed.y);
	float rad=.5*diameter.y;
	float f=seed.z;
	float depth=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	float clearance=VERTEX.z-view.z/view.w;
	vec3 sun=mat3(VIEW_MATRIX)*key_ray;
	float noise,chord,density,tau;
	// The packet carries its moisture below minus one.
	float clay=packet*clay_at(MODEL_MATRIX[3].xyz,-1.-seed.y);
	float sticky=max(soil.x,clay);
	if(water>.5){
		density=veil(p,noise);
		chord=sqrt(max(0.,1.-dot(p,p)));
		tau=1.35*seed.w*density*clamp(clearance/max(.04,.7*rad)+.5,0.,1.);
	}else if(packet>.5){
		density=thrown(p,sticky,noise);
		chord=sqrt(max(0.,1.-dot(p,p)));
		// Fade into the wheel or the sand behind instead of cutting a line.
		tau=1.72*seed.w*density*clamp(clearance/max(.04,.7*rad)+.5,0.,1.);
	}else{
		float a=seed.x*TAU+f*(seed.y-.5)*2.9;
		mat2 spin=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
		vec2 q=spin*p*.188+seed.xy+vec2(-.061,.091)*f;
		float roll=turbulence(q);
		vec2 curl=vec2(roll,turbulence(q+.42));
		vec2 fold=q+.094*curl;
		float detail=turbulence(fold*2.66-f*.075);
		float fine=turbulence(fold*10.78+.14*detail);
		noise=roll+.62*detail+.36*fine;
		// Approximate the eye chord through each warped lobe. Shorten that
		// chord by the opaque scene depth so wheels can enter the cloud.
		float body=1.-dot(p,p);
		float thickness=max(0.,body+(1.67-.51*jet)*noise);
		chord=sqrt(thickness);
		float path=clamp(clearance/max(.01,rad)+chord,0.,2.*chord);
		density=smoothstep(0.,.88,thickness)*smoothstep(0.,.47,body);
		tau=path*density*seed.w*mix(1.02,.49,jet);
		// Keep thin gaps between grains on the edge of the moving sheet.
		tau*=mix(1.,.44+smoothstep(-.24,.25,fine+.51*detail),jet);
		// Damp ground gives up little dust.
		tau*=1.-.45*soil.x;
	}
	// Keep the sightline clear when a chase camera enters its own
	// plume. Thin the nearby core gradually across an angular cone,
	// without cutting a hole at the rider silhouette. Each viewport
	// evaluates its own ray, independent of the other camera or HUD.
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	float center=1.-smoothstep(.093,.251,length(angle*vec2(1.,.79)));
	float near_view=1.-smoothstep(5.64,8.1,-VERTEX.z);
	tau*=1.-.918*center*near_view;
	float alpha=1.-exp(-tau);
	thin=mix(exp(-2.6*tau),1.,water);
	// A light ray from the visible shell passes through more dust on
	// the far side. In the core the sunlight is filtered to warm brown.
	if(packet+water>.5){
		vec2 travel=(mat3(VIEW_MATRIX)*MODEL_MATRIX[2].xyz).xy;
		vec2 axis=length(travel)<.001?vec2(1.,0.):normalize(travel);
		sun.xy=vec2(dot(axis,sun.xy),dot(vec2(-axis.y,axis.x),sun.xy));
	}
	vec3 shell=vec3(p,chord*.74);
	float towards=dot(shell,sun);
	float cover=sqrt(max(0.,towards*towards+1.-dot(shell,shell)))-towards;
	float transmission=exp(-max(0.,cover)*(.86+1.36*jet)*density);
	vec3 fill=mix(vec3(.560,.340,.196),vec3(.46,.290,.160),jet);
	vec3 tint=mix(vec3(.80,.555,.335),vec3(.74,.500,.285),jet);
	// A tall column of dust shades itself all the way through.
	float column=smoothstep(3.2,6.,diameter.y)*(1.-water);
	fill*=1.-.42*column;
	tint*=1.-.34*column;
	if(packet>.5){
		// Thick strands shade themselves, and thin ones let the sun through.
		fill=vec3(.262,.156,.084);
		tint=vec3(.660,.435,.252);
		transmission=clamp(exp(-max(0.,cover)*1.15*density*seed.w)+.62*noise,0.,1.);
		transmission*=1.-.63*(-1.-seed.y);
		// Wet strings are lumpy. The thick parts stay dark and catch a sheen.
		transmission=mix(transmission,smoothstep(-.12,.55,noise)*(.35+.65*transmission),sticky);
		fill*=mix(vec3(1.),CLAY,clay);
		tint*=mix(vec3(1.),CLAY,clay);
	}
	vec3 shore=shore_sand(MODEL_MATRIX[3].z);
	fill*=shore;
	tint*=shore;
	fill=mix(fill,mix(vec3(.150,.105,.068),vec3(.034,.020,.011),packet),soil.x);
	tint=mix(tint,mix(vec3(.330,.250,.175),vec3(.112,.066,.035),packet),soil.x);
	fill=mix(fill,vec3(.105,.102,.098),soil.y);
	tint=mix(tint,vec3(.330,.312,.285),soil.y);
	fill=mix(fill,mix(vec3(.40,.49,.52),vec3(.17,.135,.095),.62*soil.x),water);
	tint=mix(tint,mix(vec3(.93,.98,1.),vec3(.56,.47,.37),.62*soil.x),water);
	ALBEDO=mix(fill,tint,transmission)*clamp(.86+.84*noise*(1.-.55*packet),.42,1.29);
	ALBEDO*=weather;
	ALPHA=alpha*smoothstep(.85,2.97,-VERTEX.z);
}
void light(){
	// Forward scattering gives backlit fines a soft golden edge, while the thick
	// middle of a cloud stays in its own shade. Keep skylight in the umbra,
	// including other lobes of this plume.
	float through=pow(max(0.,dot(-VIEW,LIGHT)),5.)*mix(.16,1.,thin);
	float scatter=.29+1.06*through;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(scatter/PI)*mix(ATTENUATION,sqrt(ATTENUATION),.45);
}
