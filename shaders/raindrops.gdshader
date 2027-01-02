shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// The drops that fall past the eye. As with the grains in storm_grains.gdshader, each has its place
// in a room that goes with the camera and repeats, but it stands in the world, where only its fall
// and the wind move it. Three rooms: drops close by, farther off and in the distance. What falls
// beyond them is in downpour.gdshader. The last kind are splashes, on ground that does not
// swallow the drops. UV2.x is the turn of a drop in its mesh. See Raindrops.cs.
#include "res://shaders/gale.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// Millimetres an hour, how fast the eye moves, and how far the wind has carried the drops and how fast it does.
uniform float rain;
uniform vec3 pace;
uniform vec4 drift;
const int CLOSE=4096,MIDDLE=12288,DROPS=19456,MESH=128;
const float SHUTTER=.014,SPLASHES=18.;
varying flat float strength;
varying flat float splash;  // How old a splash is, from 0 to 1. Below zero it is a drop.
varying flat float throw;

void vertex(){
	int n=INSTANCE_ID*MESH+int(UV2.x);
	vec4 r=lot(n+50021),s=lot(n+60013);
	vec3 eye=CAMERA_POSITION_WORLD;
	vec2 corner=VERTEX.xy;
	float plenty=1.-exp(-rain/42.),lens=abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	VERTEX=vec3(0.);
	NORMAL=unit(VIEW_MATRIX[1].xyz+vec3(0.,0.,.6),vec3(0.,0.,1.));
	strength=0.;
	splash=-1.;
	if(n<DROPS){
		float room=n<CLOSE?8.:n<MIDDLE?24.:48.,tall=n<CLOSE?8.:n<MIDDLE?16.:24.;
		// The clock turns over after 720 seconds, so each falls a whole number of rounds.
		float rounds=floor(mix(7.,9.6,s.x)*720./tall);
		vec3 p=vec3(r.x*room+drift.x,tall*(r.z-fract(breeze.x/TAU*rounds)),r.y*room+drift.y),size=vec3(room,tall,room);
		p=eye+mod(p-eye+.5*size,size)-.5*size;
		float away=distance(p,eye);
		strength=smoothstep(s.w-.06,s.w+.06,1.08*plenty)*(1.-smoothstep(.34*room,.49*room,away));
		if(strength>.01 && dot(p-eye,INV_VIEW_MATRIX[2].xyz)<1. && p.y>max(ground_at(p.xz),standing(p.xz))){
			vec3 past=(vec3(drift.z,-rounds*tall/720.,drift.w)-pace)*SHUTTER;
			vec3 a=(VIEW_MATRIX*vec4(p-past,1.)).xyz,b=(VIEW_MATRIX*vec4(p,1.)).xyz;
			strength*=smoothstep(.4,1.3,min(-a.z,-b.z));
			if(strength>.01 && max(a.z,b.z)<-.2){
				vec3 seen=mix(a,b,UV.x);
				// Never thinner than a pixel, or it would come and go. It is fainter instead.
				float wide=mix(.0009,.0028,s.y*s.y),drawn=max(wide,-1.25*seen.z/lens);
				vec2 run=b.xy/b.z-a.xy/a.z;
				run=-run/max(length(run),1e-5);
				seen.xy+=run*(drawn*(UV.x*2.-1.))+vec2(-run.y,run.x)*(drawn*(UV.y*2.-1.));
				// The longer the streak, the shorter it covers each point of it.
				strength*=.60*pow(max(0.,wide/drawn),.45)*sqrt(max(0.,min(1.,.15/length(past))));
				VERTEX=seen;
			}
		}
	}else{
		// Each falls somewhere else the next time.
		float turn=breeze.x/TAU*floor(mix(4.5,7.,s.x)*720.)+s.y;
		vec4 seat=lot(n*6007+int(floor(turn)));
		vec2 at=eye.xz+mod(seat.xy*SPLASHES-eye.xz+.5*SPLASHES,SPLASHES)-.5*SPLASHES;
		float away=distance(at,eye.xz);
		if(away<.48*SPLASHES && dot(vec3(at.x,eye.y-1.,at.y)-eye,INV_VIEW_MATRIX[2].xyz)<1.){
			float ground=ground_at(at),level=standing(at),soil=textureLod(island_cover,coarse_uv(at),0.).a;
			float hard=level>ground?1.:dot(textureLod(island_rock,coarse_uv(at),0.),vec4(1.,1.,1.,.6))+.8*max(soil,textureLod(island_tint,coarse_uv(at),0.).a);
			strength=step(seat.z,plenty*hard)*(1.-smoothstep(.30*SPLASHES,.48*SPLASHES,away));
			vec3 seen=(VIEW_MATRIX*vec4(at.x,max(ground,level)+.03,at.y,1.)).xyz;
			if(strength>.01 && seen.z<-.5){
				splash=fract(turn);
				throw=seat.w;
				float metres=mix(.018,.05,seat.w*seat.w),drawn=max(metres,-2.6*seen.z/lens);
				strength*=.75*pow(max(0.,metres/drawn),.7)*(1.-splash);
				seen+=vec3(corner.x,0.,0.)*drawn*1.2+VIEW_MATRIX[1].xyz*(drawn*(.5+.5*corner.y)*1.5);
				VERTEX=seen;
			}
		}
	}
}

void fragment(){
	float cover;
	vec2 t=UV*2.-1.;
	if(splash<0.)cover=max(0.,1.-t.y*t.y)*(1.-t.x*t.x*t.x*t.x);
	else{
		// A few beads that fly apart over the spot where it burst.
		float y=1.-UV.y;
		cover=.45*(1.-smoothstep(0.,.3,y))*max(0.,1.-t.x*t.x);
		for(int i=0;i<5;i++){
			vec2 way=fract(vec2(throw*37.1,throw*91.7)*float(i+1));
			vec2 bead=vec2(t.x-(way.x*2.-1.)*(.15+.75*splash),y-mix(.5,3.5,way.y)*splash*(1.-splash));
			cover+=.8*exp(-mix(60.,160.,way.x)*dot(bead,bead));
		}
	}
	cover*=strength;
	if(cover<.004) discard;
	// It shows the sky of the other side.
	ALBEDO=vec3(.70,.76,.82);
	ALPHA=clamp(cover,0.,1.);
	ROUGHNESS=1.;
	SPECULAR=0.;
}

void light(){
	// Lamps and a low sun shine through it.
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*((.55+1.2*through)/PI);
}
