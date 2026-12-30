#include "res://shaders/clouds.gdshaderinc"
#ifdef WATER_OPTICS
uniform sampler2D opaque : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D sunlight : repeat_enable, filter_linear_mipmap;
#endif
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D ripple_map : repeat_disable, filter_linear;
// Wavelets, gusts and bubbles, shared with the sea.
uniform sampler2D spectrum : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 field_scale;
uniform bool disturbed = false;
uniform float seconds;
varying vec3 world;
varying vec2 local_pos;
// The current, in metres a second. Everything that floats moves with it.
const vec2 DRIFT = vec2(.31,.09);
// Turns world metres so that the wavelets run down the current.
const mat2 DOWNSTREAM = mat2(vec2(.279,.960),vec2(-.960,.279));

// A fixed shoreline with a denser grid near the current camera. Both
// views sample the same world-space waves even on opposite banks.
float displacement(float height) { return .24*tanh(height/.24); }

// Short waves that ride on the current: height, then its two slopes. Slow gusts
// swell and bend the trains, so their crests never line up for long.
vec3 riffle(vec2 q, float gust) {
	const mat4 k = mat4(vec4(2.31,-.33,0.,0.),vec4(3.02,2.20,0.,0.),vec4(4.31,-3.74,0.,0.),vec4(7.42,3.36,0.,0.));
	const vec4 rate = vec4(4.05,5.67,7.26,8.93);
	vec4 high = vec4(.0095,.0065,.0042,.0026)*(.35+1.35*gust);
	vec4 phase = vec4(dot(k[0].xy,q),dot(k[1].xy,q),dot(k[2].xy,q),dot(k[3].xy,q))
	           - rate*seconds + vec4(5.,-4.,7.,-6.)*gust;
	vec4 slope = cos(phase)*high;
	return vec3(dot(sin(phase),high),
		slope.x*k[0].x+slope.y*k[1].x+slope.z*k[2].x+slope.w*k[3].x,
		slope.x*k[0].y+slope.y*k[1].y+slope.z*k[2].y+slope.w*k[3].y);
}
float gust_at(vec2 q) { return smoothstep(.28,.72,textureLod(spectrum,q*.0113,2.).b); }

void vertex() {
	vec2 extent = vec2(148.,148./1.45);
	vec2 q = VERTEX.xz/extent;
	vec2 eye = CAMERA_POSITION_WORLD.xz-MODEL_MATRIX[3].xz;
	vec2 center = clamp(eye,-extent*.8,extent*.8);
	vec2 span = extent-center*sign(q);
	local_pos = center+q*mix(vec2(19.,15.),span,q*q);
	VERTEX.xz = local_pos;
	float fade = 1.-smoothstep(13.,48.,distance(local_pos,eye));
	vec2 floating = local_pos-DRIFT*seconds;
	float height = fade>0. ? riffle(floating,gust_at(floating)).x : 0.;
	if (disturbed) {
		vec2 state_uv = vec2(.5)+local_pos*field_scale;
		height += displacement(textureLod(ripple_map,state_uv,0.).r);
	}
	VERTEX.y += height*fade;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

#ifdef WATER_OPTICS
float edge_fade(vec2 uv) {
	vec2 d = min(uv,1.-uv);
	return smoothstep(.002,.045,min(d.x,d.y));
}

#endif

void fragment() {
	vec2 p = local_pos;
	vec2 radius = p * vec2(1., 1.45);
	if (dot(radius,radius) > 148.*148.) discard;
	float raw = textureLod(scene_depth, SCREEN_UV, 0.).r;
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,raw,1.);
	vec3 below = VERTEX-view_pos.xyz/view_pos.w;
	float depth = max(0., (mat3(INV_VIEW_MATRIX)*below).y);
	float away = length(VERTEX);
	float near = 1.-smoothstep(13.,48.,away);
	vec2 q = p - DRIFT*seconds;
	float gust = gust_at(q);
	// Two scales of wavelets run down the current, a little faster than it.
	// Their mips flatten them in the distance, where the glint broadens instead.
	vec2 stream = DOWNSTREAM*q;
	const mat2 slant = mat2(vec2(.88,-.475),vec2(.475,.88));
	vec4 broad = texture(spectrum,stream/13.-vec2(0.,.011)*seconds);
	vec4 fine = texture(spectrum,slant*stream/4.3-vec2(0.,.041)*seconds);
	vec2 wavelet = transpose(DOWNSTREAM)*((broad.rg-.5)+.62*(transpose(slant)*(fine.rg-.5)));
	float a = broad.b*2.-1., b = fine.b*2.-1.;
	// The last few centimetres over the sand drag the waves down to a smooth film.
	float free = .16+.84*smoothstep(.008,.15,depth);
	vec2 slope = wavelet*(.13+.23*gust)*free;
	if (near>0.) slope -= riffle(q,gust).yz*near*free;
	float churn = 0.;
	float silt = 0.;
	if (disturbed) {
		vec2 eddy = wavelet*.55+vec2(a,b)*.05;
		vec2 state_uv = vec2(.5)+(p+eddy)*field_scale;
		vec3 disturbance = textureLod(ripple_map,state_uv,0.).rgb;
		// Use the unwarped height for the broad normal. The finer streaks
		// of sediment and foam move around that rolling crest.
		vec2 center = vec2(.5)+(p+.24*eddy)*field_scale;
		vec2 step_x = vec2(.19,0.)*field_scale;
		vec2 step_z = vec2(0.,.19)*field_scale;
		float dx = displacement(textureLod(ripple_map,center-step_x,0.).r)
		         - displacement(textureLod(ripple_map,center+step_x,0.).r);
		float dz = displacement(textureLod(ripple_map,center-step_z,0.).r)
		         - displacement(textureLod(ripple_map,center+step_z,0.).r);
		slope += vec2(dx,dz)*(1.-smoothstep(15.,72.,away))/.38;
		churn = 1.-exp(-1.12*disturbance.g);
		silt = (1.-exp(-1.6*disturbance.b))*smoothstep(.01,.19,depth);
	}
	vec3 n = normalize(vec3(slope.x,1.,slope.y));
	NORMAL = mat3(VIEW_MATRIX)*n;
	float cosine = clamp(dot(NORMAL,VIEW),0.,1.);
	float fresnel = .0204+.9796*pow(1.-cosine,5.);
	// Bubbles cover the churned water and open into lace as they burst. The wind
	// leaves a thin broken line of them where the water ends.
	float lace = clamp(.95*broad.a+.75*fine.a+.22*a,0.,1.);
	float rim = smoothstep(.004,.016,depth)*(1.-smoothstep(.02,.065,depth+.02*b))*smoothstep(.35,.9,gust+.3*a);
	float bubbles = max(churn,.42*rim);
	float foam = .92*smoothstep(.0,.46,bubbles*1.12-(1.-lace));
#ifdef WATER_OPTICS
	// Trace the transmitted ray to the estimated bed plane. Reject a
	// foreground rig, post, bank or screen edge at the refracted location.
	vec3 up = mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 ray = refract(-VIEW,NORMAL,.7502);
	float path = min(depth/max(.45,-dot(ray,up)),1.6);
	vec3 hit = VERTEX + ray*path;
	vec4 clip = PROJECTION_MATRIX*vec4(hit,1.);
	vec2 uv = .5+.5*clip.xy/max(.01,clip.w);
	float bottom = textureLod(scene_depth,uv,0.).r;
	vec4 check = INV_PROJECTION_MATRIX*vec4(uv*2.-1.,bottom,1.);
	float submerged = dot(up,VERTEX-check.xyz/check.w);
	float confidence = edge_fade(uv)*smoothstep(.004,.08,submerged)
	                 * (1.-smoothstep(.25,.77,abs(submerged-depth)));
	vec3 bed = mix(textureLod(opaque,SCREEN_UV,0.).rgb,textureLod(opaque,uv,0.).rgb,
		confidence*(1.-smoothstep(15.,63.,away)));
	// The soaked bed is drawn for the bank. Under water its grains are clear again.
	// The first millimetres only soak it, which draws a dark line around the edge.
	bed *= 1.-.30*smoothstep(.0,.004,depth)*(1.-smoothstep(.008,.05,depth))+.75*smoothstep(.02,.12,depth);
	// Every wavelet is a lens. Gather its light on the visible point of the bed.
	// Foam floats above that point, so its shadow falls beside it.
	if (away<40. && depth>.015 && key_ray.y>.08) {
		vec3 floor_p = world+mat3(INV_VIEW_MATRIX)*mix(-below,ray*path,confidence);
		vec2 st = DOWNSTREAM*(floor_p.xz+key_ray.xz/key_ray.y*depth-DRIFT*seconds)/2.7;
		float lod = clamp(log2(max(.001,max(length(dFdx(p)),length(dFdy(p))))*190.),0.,8.);
		vec2 bend = wavelet*.05;
		vec2 focus = mix(textureLod(sunlight,st+bend-vec2(0.,.035)*seconds,lod).rg,
			textureLod(sunlight,slant*st*.71-bend-vec2(.012,.052)*seconds,lod).rg,.5)*4.-1.;
		float lit = (1.-shade_at(world))*(1.-silt)*(1.-smoothstep(22.,40.,away))*smoothstep(.08,.5,key_ray.y);
		bed *= 1.+lit*smoothstep(.015,.22,depth)*(.62*mix(focus.r,focus.g,smoothstep(.10,.45,depth)));
		if (bubbles>.05) {
			vec2 over = DOWNSTREAM*(floor_p.xz-MODEL_MATRIX[3].xz+key_ray.xz/key_ray.y*depth-DRIFT*seconds);
			float shade = .95*textureLod(spectrum,over/13.-vec2(0.,.011)*seconds,lod).a
			            + .75*textureLod(spectrum,slant*over/4.3-vec2(0.,.041)*seconds,lod+1.).a+.22*a;
			bed *= 1.-.55*lit*smoothstep(.0,.46,bubbles*1.12-(1.-shade));
		}
	}
	// Red light falls off first in clear water. Suspended sediment
	// shortens the visible path and warms the scattered component.
	vec3 transmit = exp(-path*(vec3(2.75,1.32,1.40)+silt*5.1));
#endif
	float scatter = clamp(silt*(.94+.18*a+.12*b),0.,1.);
	vec3 water = mix(vec3(.058,.142,.108),vec3(.012,.070,.074),smoothstep(.0,.7,depth));
	vec3 ochre = mix(vec3(.39,.244,.113),vec3(.139,.083,.039),smoothstep(.05,.6,depth));
	water = mix(water,ochre,scatter);
	ROUGHNESS = mix(mix(.055,.25,smoothstep(8.,150.,away)),.72,foam);
	SPECULAR = .35;
	float edge_alpha = smoothstep(.0,.014,depth);
#ifdef WATER_OPTICS
	vec3 tint = water*(1.-transmit);
	ALBEDO = mix(tint,vec3(.82,.89,.85),foam)*open_shade(world);
	EMISSION = bed*transmit*(1.-foam)*(1.-fresnel);
	// Short screen-space reflections on the banks and vehicle. Sky light
	// supplies the fallback at grazing angles and outside this camera.
	vec3 reflected = reflect(-VIEW,NORMAL);
	float visible = smoothstep(.0,.13,dot(reflected,up))*smoothstep(.02,.12,fresnel)
	              * (1.-smoothstep(24.,66.,away))*(1.-foam);
	if (visible>.012) {
		float along = .34+.025*min(14.,away);
		for (int i=0; i<6; i++) {
			vec3 source = VERTEX+reflected*along;
			vec4 projected = PROJECTION_MATRIX*vec4(source,1.);
			vec2 loc = .5+.5*projected.xy/max(.02,projected.w);
			if (max(abs(loc.x-.5),abs(loc.y-.5))>=.5) break;
			float sample_depth = textureLod(scene_depth,loc,0.).r;
			vec4 pos = INV_PROJECTION_MATRIX*vec4(loc*2.-1.,sample_depth,1.);
			vec3 sample_point = pos.xyz/pos.w;
			float dz = sample_point.z-source.z;
			float span = .13+.41*along;
			if (dz>=0. && dz<span) {
				float rise = dot(sample_point-VERTEX,up);
				float weight = visible*edge_fade(loc)*smoothstep(.001,.12,rise)
				             * (1.-smoothstep(.45*span,span,dz));
				vec3 reflected_color = textureLod(opaque,loc,0.).rgb;
				EMISSION += weight*fresnel*reflected_color;
				ALBEDO *= 1.-weight*fresnel;
				SPECULAR *= 1.-weight;
				break;
			}
			along = along*1.93+.17;
		}
	}
	ALPHA = edge_alpha;
#else
	// The light path keeps all wake channels and visual displacement.
	// Direct blending avoids the full-screen copy for optical rays.
	ALBEDO = mix(water,vec3(.82,.89,.85),foam)*open_shade(world);
	ALPHA = edge_alpha*clamp(.15+.72*(1.-exp(-3.6*depth))+.32*fresnel+.29*silt+foam,0.,.96);
#endif
}
