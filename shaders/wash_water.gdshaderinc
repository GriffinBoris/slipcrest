#include "res://shaders/clouds.gdshaderinc"
#ifdef WATER_OPTICS
uniform sampler2D opaque : hint_screen_texture, repeat_disable, filter_linear;
#endif
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D ripple_map : repeat_disable, filter_linear;
uniform vec2 field_scale;
uniform bool disturbed = false;
uniform float seconds;
varying vec3 world;
varying vec2 local_pos;

// A fixed shoreline with a denser grid near the current camera. Both
// views sample the same world-space waves even on opposite banks.
float displacement(float height) { return .135*tanh(height/.135); }

void vertex() {
	vec2 extent = vec2(148.,148./1.45);
	vec2 q = VERTEX.xz/extent;
	vec2 eye = CAMERA_POSITION_WORLD.xz-MODEL_MATRIX[3].xz;
	vec2 center = clamp(eye,-extent*.8,extent*.8);
	vec2 span = extent-center*sign(q);
	local_pos = center+q*mix(vec2(19.,15.),span,q*q);
	VERTEX.xz = local_pos;
	float fade = 1.-smoothstep(13.,48.,distance(local_pos,eye));
	float height = .006*sin(dot(local_pos,vec2(1.42,2.95))-seconds*4.76)
	             + .010*sin(dot(local_pos,vec2(-2.56,1.15))-seconds*3.8);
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
	float depth = max(0., (mat3(INV_VIEW_MATRIX)*(VERTEX-view_pos.xyz/view_pos.w)).y);
	vec2 q = p - vec2(.31,.09)*seconds;
	// Reuse the weather field at three independent wind scales. Filter
	// the short chop by footprint so distant water doesn't turn into lines.
	float swell = texture(cloud_cells,q*.034).r;
	vec2 fold = vec2(.77*q.x-.64*q.y,.64*q.x+.77*q.y);
	float a = texture(cloud_cells,fold*vec2(.095,.29)+swell*.16).r*2.-1.;
	float b = texture(cloud_cells,(p+vec2(.11,-.06)*seconds)*vec2(.39,.21)+.19*swell).r*2.-1.;
	float c = texture(cloud_cells,fold*vec2(.53,.93)+.03*vec2(b,a)).r*2.-1.;
	float near = 1.-smoothstep(15.,72.,length(VERTEX));
	vec2 slope = vec2(.091*a+.058*b+.071*c*near,.096*b-.021*a+.055*c*near);
	float churn = 0.;
	float silt = 0.;
	if (disturbed) {
		vec2 eddy = vec2(b,a)*.20+vec2(c,-b)*.068;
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
		slope += vec2(dx,dz)*near/.38;
		churn = 1.-exp(-1.12*disturbance.g);
		silt = (1.-exp(-1.6*disturbance.b))*smoothstep(.01,.19,depth);
	}
	slope -= vec2(.0085,.0177)*cos(dot(p,vec2(1.42,2.95))-seconds*4.76)*near;
	slope -= vec2(-.0256,.0115)*cos(dot(p,vec2(-2.56,1.15))-seconds*3.8)*near;
	vec3 n = normalize(vec3(slope.x,1.,slope.y));
	NORMAL = mat3(VIEW_MATRIX)*n;
	float cosine = clamp(dot(NORMAL,VIEW),0.,1.);
	float fresnel = .0204+.9796*pow(1.-cosine,5.);
	float edge = 1.-smoothstep(.005,.067,depth);
	float foam = clamp(churn*(.55+.71*c+.39*a+.41*b)+edge*smoothstep(.08,.73,a+b)*.53,0.,.95);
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
		confidence*(1.-smoothstep(15.,63.,length(VERTEX))));
	// Red light falls off first in clear water. Suspended sediment
	// shortens the visible path and warms the scattered component.
	vec3 transmit = exp(-path*(vec3(4.05,2.15,1.92)+silt*5.1));
#endif
	float scatter = clamp(silt*(.94+.18*a+.12*b),0.,1.);
	vec3 water = mix(vec3(.042,.224,.185),vec3(.009,.067,.088),smoothstep(.0,.7,depth));
	vec3 ochre = mix(vec3(.39,.244,.113),vec3(.139,.083,.039),smoothstep(.05,.6,depth));
	water = mix(water,ochre,scatter);
	water = mix(water,vec3(.19,.35,.42),fresnel*.35);
	ROUGHNESS = .19+.056*c*near+.43*foam;
	SPECULAR = .35;
	float edge_alpha = smoothstep(.001,.045,depth);
#ifdef WATER_OPTICS
	vec3 tint = water*(1.-transmit);
	ALBEDO = mix(tint,vec3(.82,.89,.85),foam)*open_shade(world);
	EMISSION = bed*transmit*(1.-foam)*(1.-fresnel);
	// Short screen-space reflections on the banks and vehicle. Sky light
	// supplies the fallback at grazing angles and outside this camera.
	vec3 reflected = reflect(-VIEW,NORMAL);
	float visible = smoothstep(.0,.13,dot(reflected,up))*smoothstep(.02,.12,fresnel)
	              * (1.-smoothstep(24.,66.,length(VERTEX)))*(1.-foam);
	if (visible>.012) {
		float along = .34+.025*min(14.,length(VERTEX));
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
