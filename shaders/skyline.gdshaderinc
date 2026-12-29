uniform sampler2D ranges : repeat_enable, filter_linear_mipmap;
uniform vec3 solar;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform sampler2D daylight : filter_linear_mipmap, repeat_enable;
uniform float bearing = .785398;
uniform int climate;

// A far mountain profile is a depth and normal field, separate from
// the playable dunes. Fog fills the lower passes and separates the belts.
vec3 skyline(vec3 background, vec3 dir, float phi, float alt, vec3 beam, float gold, float night){
	// The mountain chain terminates against the coastal plain. This is
	// a fixed compass bearing, shared by the sky and its reflection map.
	float inland=smoothstep(-.12,.28,dir.z);
	if(alt>.215 || alt<-.025 || inland==0.)return background;
	vec2 uv=vec2(.134+phi/TAU,1.-(alt*1.185+.031)/.287);
	vec4 range_data=textureLod(ranges,uv,.42);
	if(range_data.a<.002)return background;
	vec2 axis=normalize(dir.xz);
	vec2 n=range_data.rg*2.-1.;
	vec2 xz=axis*n.y+vec2(axis.y,-axis.x)*n.x;
	vec3 norm=vec3(xz.x,sqrt(max(.001,1.-dot(n,n))),xz.y);
	float sun=max(0.,dot(norm,beam));
	float depth=range_data.b;
	float haze=.327*depth+.573*exp(-max(0.,alt)*18.);
	float forward=pow(max(0.,dot(beam,dir)),5.);
	vec3 light=mix(vec3(.218,.137,.091),vec3(.23,.073,.036),gold);
	vec3 shadow=mix(vec3(.046,.052,.082),vec3(.072,.041,.055),gold);
	vec3 body=shadow+light*sun*(.63+.37*norm.y);
	body=mix(body,vec3(.006,.01,.021)+vec3(.007,.013,.026)*sun,night);
	vec3 mist=mix(vec3(.302,.321,.362),vec3(.39,.125,.085),gold);
	mist=mix(mist,vec3(.029,.045,.084),night);
	mist+=mix(vec3(.206,.157,.12),vec3(.57,.215,.09),gold)*forward*(1.-night);
	vec3 peaks=mix(body,mist,clamp(haze+.08+.13*forward,0.,1.));
	peaks=mix(peaks,background,.095*depth+.23*forward);
	return mix(background,peaks,range_data.a*inland);
}
