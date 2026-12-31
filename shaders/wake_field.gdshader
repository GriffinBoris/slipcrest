shader_type canvas_item;
render_mode unshaded, blend_add, skip_vertex_transform;

// One stroke of the path of a tire or a frame, seen from above. The transform
// holds its two ends in texels and their ages, the rest what the machine did to
// the water there. Two values share each number, one per end.
uniform float pitch = 6.;
varying float side;
varying vec3 run;
varying vec4 swept;
varying float silt;

vec2 ends(float packed) {
	float a = floor(packed/4096.);
	return vec2(a,packed-a*4096.)/4095.;
}

void vertex() {
	float k = UV.y;
	float age = mix(MODEL_MATRIX[3].x,MODEL_MATRIX[3].y,k);
	vec2 at = mix(MODEL_MATRIX[0].xy,MODEL_MATRIX[1].xy,k);
	vec2 turned = ends(INSTANCE_CUSTOM.x);
	float heading = (mix(turned.x,turned.y,k)-.5)*TAU*1.0001;
	vec2 pace = ends(INSTANCE_CUSTOM.y)*4.;
	float girth = INSTANCE_CUSTOM.z;
	// Water that has not met the tire yet has an age below zero.
	run = vec3(age,mix(pace.x,pace.y,k)*max(0.,age),girth);
	float wide = .5*girth+max(run.y*step(age,5.6)+2.8*(.22+.2*girth+.09*age),1.5*sqrt(max(0.,age)));
	side = (UV.x*2.-1.)*wide;
	VERTEX = at+vec2(-sin(heading),cos(heading))*side*pitch;
	float blend = k;
	vec2 wave = ends(COLOR.r), hole = ends(COLOR.g), foam = ends(COLOR.b), fines = ends(COLOR.a)*4.;
	swept = vec4(mix(wave.x,wave.y,blend),mix(hole.x,hole.y,blend),mix(foam.x,foam.y,blend),blend);
	silt = mix(fines.x,fines.y,blend);
}

void fragment() {
	float d = abs(side);
	float age = max(0.,run.x);
	float edge = .5*run.z;
	// A crest runs out to each side and drags smaller ones behind it.
	float width = .22+.20*run.z+.09*age;
	float x = (d-edge-.5*width-run.y)/width;
	float ridge = x>0. ? exp(-x*x) : cos(1.75*x)*exp(-.21*x*x);
	float fade = exp(-.30*age)*inversesqrt(1.+.8*age)*(1.-smoothstep(3.6,5.4,age));
	// The hole behind a tire closes from both sides, meets in the middle and
	// jumps up before it comes to rest.
	float middle = d/(edge+.12+.55*age);
	float hole = exp(-middle*middle-2.1*age)*cos(5.4*age);
	float heap = run.x<0. ? 5.*swept.w*(1.-swept.w)*exp(-d*d/(.02+1.4*edge*edge)) : 0.;
	float height = swept.x*(ridge*fade+heap)-swept.y*hole;
	// Bubbles stay where the water was churned. They spread as it mixes and are
	// gone long after the waves. A steep young crest breaks white as well.
	float spread = max(.001,edge*.95+.42*sqrt(age));
	float core = d/spread;
	float churned = exp(-1.1*core*core-.21*age)*min(1.,1.6*edge/spread+.35)*(1.-smoothstep(6.5,12.,age));
	float breaking = exp(-2.2*x*x-1.3*age)*smoothstep(.02,.16,swept.x);
	float cloud = d/(.4+edge+.33*age);
	COLOR = vec4(height,swept.z*(churned+.75*breaking+.4*heap),1.1*silt*exp(-cloud*cloud-.68*age)*(1.-smoothstep(2.75,4.,age)),1.);
}
