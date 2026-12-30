shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.365,.395,.435)
#include "res://shaders/ridge_light.gdshaderinc"
// Every surface of the town. Vertex colour is the paint, with baked occlusion in
// alpha. UV is in metres with V down, or places a sign in its atlas. UV2 holds
// the kind of surface and its age. See tools/town.py and tools/town_print.py.
uniform sampler2DArray scans:repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2D signs:source_color,repeat_disable,filter_linear_mipmap_anisotropic;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
uniform float dusk;
const int IRON=0,STEEL=1,ZINC=2,WOOD=3,PLASTER=4,CEMENT=5,PRINT=6,RUBBER=7,INSIDE=8,LAMP=9,SAND=10;
varying vec3 world;
varying vec3 local;
varying flat float kind;
varying flat float age;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	local=VERTEX;
	kind=floor(UV2.x+.5);
	age=UV2.y;
	rim_visibility=ridge_visibility(world,local.y);
}

void fragment(){
	int k=int(kind+.5);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	vec3 paint=COLOR.rgb;
	float shelter=COLOR.a;
	vec2 metres=UV;
	if(k==PRINT){
		vec4 sign_paint=texture(signs,UV);
		paint=mix(paint,sign_paint.rgb,sign_paint.a);
		metres=vec2(local.x*.81+local.z*.94,-local.y);
	}
	float layer=k==WOOD?1.:k==PLASTER?2.:k==CEMENT?3.:0.;
	vec4 scan=texture(scans,vec3(metres*(k==WOOD?.83:.5),layer));
	float shade=scan.g*2.;
	float broad=texture(grain,world.xz*.11+world.y*.13).r;
	float fine=texture(grain,metres*1.7).r;
	float run=texture(grain,vec2(metres.x*1.3,metres.y*.07)).g;
	float footprint=max(length(dFdx(world)),length(dFdy(world)));
	float upright=1.-abs(up.y);
	float relief=1.;
	vec3 finish=paint;
	float rough=.8;
	float metal=0.;
	vec3 glow=vec3(0.);

	if(k<=PRINT && k!=WOOD && k!=PLASTER && k!=CEMENT){
		// Paint fails first near the ground, along drips and at the fixings.
		float stress=age*(k==PRINT?.18:.34)+.20*(1.-smoothstep(0.,.9,local.y))*age+.34*(run-.5)*upright;
		if(k==IRON){
			vec2 screw=vec2(fract(metres.x/.3)-.32,fract(metres.y/.95)-.5)*vec2(.3,.95);
			float near=1.-smoothstep(.002,.010,footprint);
			float head=(1.-smoothstep(.008,.011,length(screw)))*near;
			float weep=(1.-smoothstep(.004,.022,abs(screw.x)))*step(0.,screw.y)*(1.-smoothstep(0.,.05+.5*run,screw.y))*near;
			stress+=.42*weep*age+.5*head*age;
			relief+=1.5*head;
			shade*=1.-.35*head;
		}
		float bare=1.-smoothstep(stress-.09,stress+.05,scan.r);
		// Years of sun turn the coat chalky, most of all on top.
		float light=dot(paint,vec3(.27,.62,.11));
		float chalk=(.16+.44*max(0.,up.y))*(.4+broad)*(k==PRINT?.5:1.);
		finish=mix(paint,vec3(light*1.18+.035),chalk)*mix(1.,shade,.42);
		finish*=.84+.32*fine;
		finish*=1.-.30*smoothstep(.50,.80,run)*upright;
		vec3 rust=mix(vec3(.060,.024,.013),vec3(.245,.092,.034),clamp(.8*scan.g+.55*fine-.1,0.,1.));
		metal=k==ZINC?.62:0.;
		if(k==ZINC){
			finish*=mix(vec3(1.),vec3(.80,.86,.92),broad);
			bare*=.75;
		}
		// Rust stains the coat below it before it lifts it.
		finish=mix(finish,finish*vec3(.74,.50,.36),smoothstep(stress+.30,stress,scan.r)*age);
		finish=mix(finish,rust,bare);
		metal*=1.-bare;
		rough=mix(k==ZINC?.42+.25*fine:.50+.30*chalk+.2*fine,.93,bare);
	}
	else if(k==WOOD){
		// A coat of paint peels to grey timber. Old boards never had one.
		float raw=smoothstep(.55,.70,age);
		float bare=(1.-smoothstep(age*.42-.05,age*.42+.05,scan.r+.18*(broad-.5)))*(1.-raw);
		vec3 timber=vec3(.205,.158,.118)*mix(1.,shade,.9);
		finish=paint*mix(1.,shade,.30)*(.86+.28*fine);
		finish=mix(finish,paint*(.40+.62*shade)*(.80+.40*broad)*mix(vec3(1.),vec3(.90,.95,1.02),run),raw);
		finish=mix(finish,timber,bare);
		finish*=1.-.26*smoothstep(.50,.80,run)*upright;
		rough=.80+.12*bare;
		relief=1.5;
	}
	else if(k==PLASTER){
		finish=paint*(.78+.30*scan.r)*mix(1.,shade,.55);
		// Rain washes the parapet and splashes the foot.
		finish*=mix(vec3(1.),vec3(.78,.73,.69),smoothstep(.45,.8,run)*upright*.75);
		finish=mix(finish,finish*vec3(.76,.69,.62),(1.-smoothstep(.05,.75+.5*broad,local.y))*.75);
		rough=.94;
		relief=2.3;
	}
	else if(k==CEMENT){
		finish=paint*(.62+.40*scan.r)*mix(1.,shade,.9)*(.85+.3*fine);
		finish*=mix(vec3(1.),vec3(.50,.46,.43),smoothstep(.52,.75,broad)*age);
		rough=.90;
		relief=1.6;
	}
	else if(k==RUBBER){
		finish=paint*(.6+.8*fine);
		rough=.70+.2*fine;
		relief=.4;
	}
	else if(k==INSIDE || k==LAMP){
		// Lamps come on at dusk. By day only what enters by the window counts.
		vec3 warm=vec3(1.,.66,.34);
		finish=paint*shelter*.8;
		glow=k==LAMP?warm*mix(.05,7.5,dusk):paint*warm*(.35+shelter)*mix(.045,.85,dusk);
		relief=0.;
	}
	else {
		finish=(age>.5?paint*(.5+.9*fine):paint*(.74+.52*fine))*(.86+.28*broad);
		rough=.96;
		relief=0.;
	}

	// Pale dust lies on ledges and is thrown up from the road.
	if(k<INSIDE){
		float dust=(1.-smoothstep(-.05,.45+.75*broad,local.y))*.62+smoothstep(.45,.95,up.y)*.55;
		dust*=(.30+.85*fine)*(k==RUBBER?.38:1.);
		finish=mix(finish,vec3(.44,.305,.19),clamp(dust,0.,.85));
		metal*=1.-dust;
		rough=mix(rough,.95,dust);
	}

	// The scans carry their relief along U and against V.
	vec2 ux=dFdx(metres),uy=dFdy(metres);
	vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
	float turn=sign(ux.x*uy.y-ux.y*uy.x);
	vec3 t=(dx*uy.y-dy*ux.y)*turn,b=(dy*ux.x-dx*uy.x)*turn;
	vec2 slope=(scan.ba*2.-1.)*relief*(k==RUBBER||k==SAND?0.:1.3);
	NORMAL=normalize(NORMAL+slope.x*t/max(1e-7,length(t))-slope.y*b/max(1e-7,length(b)));

	ALBEDO=finish*mix(.80,1.,shelter)*under_clouds(world);
	AO=shelter;
	EMISSION=glow;
	METALLIC=metal;
	ROUGHNESS=clamp(rough,.2,1.);
	SPECULAR=.32;
}
