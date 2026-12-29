#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/coast.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
#include "res://shaders/coastal_wakes.gdshaderinc"
uniform sampler2D shelf : repeat_disable, filter_linear;
uniform sampler2D inlet : repeat_disable, filter_linear;
uniform sampler2D spectrum : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_depth : hint_depth_texture, repeat_disable, filter_nearest;
#ifdef WATER_OPTICS
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
#endif
uniform float seconds;
varying vec3 sea_point;
varying vec3 macro_slope;
varying vec4 conditions;
varying float cloud_shadow;

void vertex(){
	// Rational spacing. Dense within spray range, smooth to the horizon
	// with no mesh rings or separate low-detail water plane.
	vec2 q=VERTEX.xz;
	vec3 eye=CAMERA_POSITION_WORLD;
	vec2 center=vec2(eye.x,min(eye.z,-1960.));
	float spacing=46.+.94*abs(eye.y)+.51*max(0.,eye.z+1960.);
	vec2 p=center+q*spacing/(1.-.996*abs(q));
	p.y=min(p.y,-1960.);
	vec2 uv=coast_uv(p);
	vec2 zone=coast_material(textureLod(inlet,uv,0.));
	float bed=textureLod(shelf,uv,0.).r*255.99609375-96.;
	vec3 wave=surf_at(p,bed,zone.y,seconds);
	// Stop displacing waves before neighbouring vertices are further
	// apart than a quarter of their wavelength. The fragment normal
	// carries the longer wave trains out to the optical horizon.
	float step_m=1./max(.004,1.-.996*max(abs(q.x),abs(q.y)));
	step_m*=step_m*spacing/WATER_HALF_GRID;
	float shape=1.-smoothstep(1.13,6.1,step_m);
	float detail=1.-smoothstep(.82,2.87,step_m);
	sea_point=vec3(p.x,wave.x*shape,p.y);
	if(wake_mask!=0 && detail>0.){
		vec3 page=wake_address(p);
		if(page.z!=0.)sea_point.y+=detail*swell_height(page,vec2(0.));
	}
	conditions=vec4(wave.y*detail,wave.z,clamp(zone.x,0.,1.),1.-smoothstep(8.,87.,zone.y));
	vec2 delta=vec2(.18,0.);
	float east=surf_at(p+delta.xy,bed,zone.y,seconds).x;
	float south=surf_at(p+delta.yx,bed,zone.y+.18,seconds).x;
	macro_slope=vec3((wave.xx-vec2(east,south))*(detail/.18),detail);
	cloud_shadow=shade_at(sea_point);
	VERTEX=sea_point;
}

vec3 view_hit(vec2 uv,mat4 inverse){
	float d=textureLod(water_depth,uv,0.).r;
	vec4 h=inverse*vec4(uv*2.-1.,d,1.);
	return h.xyz/max(.00001,h.w);
}

#ifdef WATER_OPTICS
float screen_margin(vec2 uv){
	vec2 d=min(uv,1.-uv);
	return smoothstep(.003,.046,min(d.x,d.y));
}
#endif

void fragment(){
	vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 delta=VERTEX-view_hit(SCREEN_UV,INV_PROJECTION_MATRIX);
	float thickness=length(delta);
	float depth=max(0.,dot(delta,up));
	float span=length(VERTEX);
	float marsh=conditions.z;
	float sea=conditions.w;
	vec2 p=sea_point.xz;
	// Superpose two oblique trains of short waves. Mip-filter the
	// normals, then broaden the distant specular lobe as they disappear.
	float phase=seconds/720.;
	vec2 q=p/24.;
	mat2 turn=mat2(vec2(.79,-.613),vec2(.613,.79));
	vec2 angle=turn*q;
	vec4 swell=texture(spectrum,(turn*angle)*.098+vec2(2.,-9.)*phase);
	vec4 long_sea=texture(spectrum,p/831.+phase*vec2(.0,-6.));
	vec2 bend=(swell.rg-.5)*.118;
	vec4 broad=texture(spectrum,q-vec2(-9.,51.)*phase+bend);
	vec4 fine=texture(spectrum,angle*2.93-vec2(31.,91.)*phase);
	vec2 ripple=(broad.rg-.5)+.49*transpose(turn)*(fine.rg-.5);
	float calm=mix(.063,.295,sea);
	vec2 chop=macro_slope.xy+calm*ripple;
	// Evaluate the swell in metres beyond the dense part of the grid.
	// Phases and derivatives are independent of the view and triangle size.
	float handoff=(1.-macro_slope.z)*sea;
	vec2 px=abs(dFdx(p)),py=abs(dFdy(p));
	if(handoff>.001){
		vec2 o=vec2(p.x,p.y+2580.);
		vec3 kx=vec3(-.034,.090,-.248),kz=vec3(.127,.233,.388);
		vec3 front=kx*o.x+kz*o.y-vec3(130.,181.,244.)*(phase*TAU)+vec3(0.,2.1,1.7);
		vec3 strain=max(px.x*abs(kx)+px.y*kz,
		                py.x*abs(kx)+py.y*kz);
		vec3 grad=cos(front)*vec3(.51+.33*sin(front.x),.275,.14)*(1.-smoothstep(vec3(.72),vec3(2.7),strain));
		float coast=1.-smoothstep(57.,154.,span);
		vec2 train=vec2(dot(grad,kx),dot(grad,kz));
		vec2 breakers=.25*(long_sea.rg-.5)+.21*transpose(turn)*(swell.rg-.5);
		chop+=handoff*mix(breakers,.096*(swell.rg-.5)-train,coast);
	}
	float churn=0.,suspension=0.;
	if(wake_mask!=0 && span<80.){
		vec3 page=wake_address(p);
		if(page.z!=0.){
			// Travel follows the original wheel contact. Only the fine
			// wind-borne surface streaks follow the background chop.
			vec2 eddy=.48*ripple+.28*(swell.gb-.5);
			vec3 response=read_wake(page,eddy);
			float local=abs(page.z)*(1.-smoothstep(46.,80.,span));
			vec2 step_m=vec2(.18,0.);
			vec2 dx=vec2(swell_height(page,-step_m.xy)-swell_height(page,step_m.xy),
				swell_height(page,-step_m.yx)-swell_height(page,step_m.yx));
			chop+=dx*((1.-smoothstep(20.,63.,span))/.36);
			churn=local*(1.-exp(-1.05*response.g));
			suspension=local*(1.-exp(-1.23*response.b))*smoothstep(.012,.21,depth);
		}
	}
	vec3 n=normalize(vec3(chop.x,1.,chop.y));
	NORMAL=mat3(VIEW_MATRIX)*n;
	float incidence=clamp(dot(NORMAL,VIEW),0.,1.);
	float fresnel=.0204+.9796*pow(1.-incidence,5.);
	float cells=texture(spectrum,angle*.53+vec2(7.,-17.)*phase).b;
	float bubbles=broad.a+.41*fine.a;
	float froth=conditions.y*smoothstep(.064,.80,conditions.x+.52*(cells-.5)+.38*(swell.b-.5)+.45*(long_sea.b-.5));
	float edge=(1.-smoothstep(.014,.32,depth))*sea;
	float lace=smoothstep(.31,.82,bubbles+.39*broad.b+.27*cells);
	float streak=smoothstep(.34,.76,.85*broad.b+.42*cells+.56*bubbles);
	float foam=clamp(froth*(.21+.85*lace)+edge*streak,0.,.96);
	foam*=1.-smoothstep(190.,800.,span);
	float washout=smoothstep(.24,.96,.63*lace+.27*broad.b+.44*cells+.32*fine.a);
	foam=mix(foam,.94,churn*(.21+.74*washout));
	float path=min(thickness,min(depth/max(.33,incidence),12.));
	float silt=smoothstep(.19,.84,marsh);
	vec3 light_water=vec3(.026,.246,.215);
	vec3 deep_water=vec3(.006,.057,.077);
	vec3 sea_color=mix(light_water,deep_water,smoothstep(.47,7.,depth));
	sea_color+=vec3(.003,.035,.027)*max(0.,conditions.x)*sea;
	vec3 bog_color=mix(vec3(.20,.124,.055),vec3(.052,.054,.023),smoothstep(.03,.51,depth));
	vec3 tint=mix(sea_color,bog_color,silt);
	vec3 plume=mix(vec3(.195,.118,.056),vec3(.092,.053,.021),silt);
	tint=mix(tint,plume,suspension*(.64+.31*broad.b));
	vec3 shade=1.-cloud_shadow*vec3(.63,.54,.38);
	vec3 white=vec3(.85,.885,.81)*(.89+.11*fine.b);
	ROUGHNESS=mix(mix(.122,.241,smoothstep(54.,630.,span)),.72,foam);
	SPECULAR=mix(.36,.17,foam);
	float alpha=smoothstep(.0006,.031,depth);
#ifdef WATER_OPTICS
	// Refract toward the bottom. Reject the foreground and use the
	// undistorted background if the ray exits this camera's frame.
	vec3 absorption=mix(vec3(1.08,.43,.29),vec3(3.2,4.54,6.51),silt);
	vec3 transmission=exp(-path*(absorption+vec3(2.7,3.8,4.6)*suspension));
	vec3 through=vec3(0.);
	if(path<11.){
		vec3 ray=refract(-VIEW,NORMAL,.7502);
		float along=min(depth/max(.42,-dot(ray,up)),3.7);
		vec4 projected=PROJECTION_MATRIX*vec4(VERTEX+ray*along,1.);
		vec2 tap=.5+.5*projected.xy/max(.01,projected.w);
		float bottom=dot(up,VERTEX-view_hit(tap,INV_PROJECTION_MATRIX));
		float confidence=screen_margin(tap)*smoothstep(.002,.083,bottom)
		              *(1.-smoothstep(.3,1.15,abs(depth-bottom)));
		through=mix(textureLod(scene,SCREEN_UV,0.).rgb,textureLod(scene,tap,0.).rgb,confidence);
	}
	ALBEDO=mix(tint*(1.-transmission),white,foam)*shade;
	EMISSION=through*transmission*(1.-foam)*(1.-fresnel);
	// Resolve the nearest reflected shore or vehicle. The environment
	// remains visible when the ray misses or a camera edge occludes it.
	vec3 reflected=reflect(-VIEW,NORMAL);
	float weight=(1.-smoothstep(16.,48.,span))*smoothstep(.025,.17,fresnel)*(1.-foam);
	if(weight>.03 && dot(up,reflected)>.012){
		float travel=.26+.016*span;
		for(int i=0;i<7;i++){
			vec3 point=VERTEX+travel*reflected;
			vec4 proj=PROJECTION_MATRIX*vec4(point,1.);
			if(proj.w<.001)break;
			vec2 tap=.5+.5*proj.xy/proj.w;
			float confidence=weight*screen_margin(tap);
			if(confidence<.002)break;
			vec3 actual=view_hit(tap,INV_PROJECTION_MATRIX);
			float margin=.13+.37*travel;
			float gap=actual.z-point.z;
			if(gap>=0. && gap<margin){
				confidence*=smoothstep(.012,.18,dot(up,actual-VERTEX))*(1.-smoothstep(.39*margin,margin,gap));
				EMISSION+=fresnel*confidence*textureLod(scene,tap,0.).rgb;
				SPECULAR*=1.-confidence;
				ALBEDO*=1.-fresnel*confidence;
				break;
			}
			travel=travel*1.82+.21;
		}
	}
	ALPHA=alpha;
#else
	ALBEDO=mix(tint,white,foam)*shade;
	ALPHA=alpha*clamp(.09+.91*(1.-exp(-path*(mix(.86,5.,silt)+suspension*4.)))+.76*fresnel+foam,0.,1.);
#endif
}
