shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
// The bright ground outside lights a wall only as far as the wall sees out.
varying float outlook;
#define SUNLIT_GROUND (outlook*vec3(.365,.385,.40))
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/foothold.gdshaderinc"
#include "res://shaders/holes.gdshaderinc"
// Everything built or stranded on the island. Vertex colour is a tint around
// neutral grey with the skylight that reaches the vertex in alpha. UV is in
// metres with V along grain and drips. UV2 holds the kind of surface and its
// wear. See tools/landmarks/kit.py and tools/landmarks/scans.py.
uniform sampler2DArray scans:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2DArray form:repeat_enable,filter_linear_mipmap;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;
uniform vec3 sand:source_color=vec3(.80,.66,.47);
uniform float dusk;
// How the bare ground turns its colour into light, as in relic_drift.gdshader.
uniform float bright=.95;
// The skylight at the place where a loose piece lies in a tunnel.
instance uniform float within=1.;
const int PLATE=0,STEEL=1,PAINT=2,SHEET=3,WOOD=4,CEMENT=5,WHITEWASH=6,LAVA=7,STONE=8,SANDSTONE=9,SALT=10,SAND=11,GLASS=12,LAMP=13,ROPE=14,BRICK=15,RIBBED=16,BRINE=17,FLUTED=18,BASALT=20;
varying vec3 world;
varying vec3 local;
varying vec3 facing;
varying flat float kind;
varying float wear;
varying vec3 cloudy;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	local=VERTEX;
	facing=NORMAL;
	kind=floor(UV2.x+.5);
	wear=UV2.y;
	// Beyond the sun's shadow map, a place that sees little sky gets no sun.
	float far=smoothstep(34.,60.,distance(world,CAMERA_POSITION_WORLD));
	cloudy=under_clouds(world);
	FIND_FOOT(world)
	outlook=smoothstep(0.,.42,COLOR.a*within);
	rim_visibility=ridge_visibility(world,VERTEX.y)*mix(1.,smoothstep(.10,.55,COLOR.a*within),far);
}

float hash(vec2 p){
	return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}

void fragment(){
	int k=int(kind+.5);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	vec3 tint=COLOR.rgb*2.;
	float open=COLOR.a*within;
	vec2 metres=UV;
	vec2 ux=dFdx(metres),uy=dFdy(metres);
	float broad=texture(grain,world.xz*.083+world.y*vec2(.11,.07)).r;
	float fine=texture(grain,metres*1.7).r;
	float run=texture(grain,vec2(metres.x*1.1,metres.y*.06)).g;
	float footprint=max(length(dFdx(world)),length(dFdy(world)));
	float close=1.-smoothstep(.003,.012,footprint);
	float upright=1.-abs(up.y);
	vec3 finish=vec3(.2);
	vec2 slope=vec2(0.);
	float rough=.9;
	float metal=0.;
	vec3 glow=vec3(0.);
	bool solid_rock=k==LAVA||k==STONE||k==SANDSTONE||k==SALT||k==BASALT;

	if(solid_rock){
		// Rock has no unwrapping. Blend three projections of the same scan.
		float layer=k==LAVA||k==BASALT?6.:k==SANDSTONE?8.:7.;
		float scale=k==LAVA?.36:.45;
		// One that hardly counts is not read.
		vec3 w=pow(abs(normalize(facing)),vec3(6.));
		w=max(w/(w.x+w.y+w.z)-.06,0.);
		w/=w.x+w.y+w.z;
		// Beds draw out the cracks of sandstone, and columns those of basalt.
		vec3 q=local*(k==SANDSTONE?vec3(.17,.60,.17):k==BASALT?vec3(.42,.13,.42):vec3(scale));
		vec3 qx=dFdx(q),qy=dFdy(q),cx=vec3(0.),cy=vec3(0.),cz=vec3(0.),fx=vec3(.5),fy=vec3(.5),fz=vec3(.5);
		if(w.x>0.){cx=textureGrad(scans,vec3(q.zy,layer),qx.zy,qy.zy).rgb;fx=textureGrad(form,vec3(q.zy,layer),qx.zy,qy.zy).rgb;}
		if(w.y>0.){cy=textureGrad(scans,vec3(q.xz,layer),qx.xz,qy.xz).rgb;fy=textureGrad(form,vec3(q.xz,layer),qx.xz,qy.xz).rgb;}
		if(w.z>0.){cz=textureGrad(scans,vec3(q.xy,layer),qx.xy,qy.xy).rgb;fz=textureGrad(form,vec3(q.xy,layer),qx.xy,qy.xy).rgb;}
		finish=cx*w.x+cy*w.y+cz*w.z;
		rough=fx.b*w.x+fy.b*w.y+fz.b*w.z;
		vec3 a=vec3(fx.rg*2.-1.,0.)*w.x,b=vec3(fy.rg*2.-1.,0.)*w.y,c=vec3(fz.rg*2.-1.,0.)*w.z;
		vec3 bend=vec3(b.x+c.x,a.y+c.y,a.x-b.y);
		NORMAL=normalize(NORMAL+(k==SALT?.45:1.25)*mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*bend);
		up=mat3(INV_VIEW_MATRIX)*NORMAL;
		float light=dot(finish,vec3(.3,.6,.1));
		if(k==LAVA){
			// Fresh glassy skins, rusty clinker and pale salt or lichen on top.
			finish=mix(finish*vec3(3.0,3.1,3.4),finish*vec3(6.2,3.9,2.7),smoothstep(.45,.85,broad)*wear);
			finish=mix(finish,vec3(.15,.145,.115)*(.6+.8*fine),smoothstep(.55,.95,up.y)*smoothstep(.45,.8,broad)*(1.-wear)*.4);
			// Out in the light it is as black as the flows of the ground. An eye
			// that has grown used to a tunnel sees more in it.
			finish*=mix(1.,.46,smoothstep(.35,.85,open));
			rough=mix(rough,.55,.25);
		}
		else if(k==BASALT){
			// Every column has weathered to its own grey, with rust in the oldest.
			finish=mix(finish*vec3(3.3,3.4,3.6),finish*vec3(5.2,3.9,2.9),.55*smoothstep(.5,.85,broad));
			// The gaps between columns are deep and never dry. Wear is one in them.
			float gap=smoothstep(.45,1.,wear);
			finish*=1.-.80*gap*gap;
			// Cooling left a joint across every metre or two.
			float joint=abs(fract(UV.y*.62+.31*sin(UV.y*.83+tint.x*40.))-.5)/.62;
			joint=1.-smoothstep(.0,.030+footprint,joint+.02*fine);
			finish*=1.-.55*joint*upright*(1.-.6*smoothstep(.02,.08,footprint));
			// Birds whiten the crowns and lichen the dry side of them.
			finish=mix(finish,vec3(.27,.26,.22)*(.6+.8*fine),smoothstep(.55,.95,up.y)*smoothstep(.40,.75,broad*.6+fine*.4)*smoothstep(5.,12.,world.y)*.6);
			finish=mix(finish,vec3(.20,.155,.055)*(.6+.8*fine),smoothstep(.58,.80,broad)*smoothstep(.45,.7,fine)*smoothstep(4.,9.,world.y)*.35);
			rough=mix(rough,.6,.3);
		}
		else if(k==SALT){
			finish=mix(vec3(light),vec3(.33),.72)*2.35*mix(vec3(1.),vec3(1.02,.94,.90),wear*broad);
			rough=.62+.3*fine;
		}
		else{
			if(k==SANDSTONE)finish*=.62+.80*texture(grain,vec2(local.y*.41+.05*broad,.37)).r;
			finish*=mix(vec3(1.),vec3(.62,.60,.57),wear*smoothstep(.45,.8,broad));
		}
		finish*=tint*(.82+.36*broad);
		if(k!=SALT){
			// Rock stays dark and slimy as high as a tide reaches.
			float line=world.y+.7*(broad-.5)+.3*(fine-.5);
			// The swell breaks high against rock that stands in open water.
			float splash=k==BASALT?1.7+1.6*(texture(grain,world.xz*.021+.4).r-.35):0.;
			float sea=1.-smoothstep(HIGH_WATER-.25+splash*.6,HIGH_WATER+.65+splash,line);
			finish=mix(finish,vec3(.030,.034,.014)*(.6+fine),.6*(1.-smoothstep(HIGH_WATER-.9,HIGH_WATER+.45*splash,line)));
			finish*=1.-.5*sea;
			rough=mix(rough,.30+.25*fine,.8*sea);
		}
	}
	else if(k==PLATE){
		// Strakes of plate five and a half metres long lap one another.
		float strake=floor(metres.y/1.30);
		float shift=fract(strake*.5)*2.75+fract(strake*.37)*.8;
		float butt=floor((metres.x+shift)/5.5);
		vec2 plate=vec2(strake,butt);
		float own=hash(plate);
		vec2 jump=vec2(own*7.,hash(plate+9.)*5.);
		vec2 q=metres+jump;
		float scab=smoothstep(.30,.72,broad*.7+.55*fine+.25*own-.16);
		vec3 flaked=textureGrad(scans,vec3(q.yx*.62,1.),ux.yx*.62,uy.yx*.62).rgb;
		vec3 ff=textureGrad(form,vec3(q.yx*.62,1.),ux.yx*.62,uy.yx*.62).rgb;
		vec3 coarse=flaked,fc=ff;
		if(scab<.97){
			coarse=textureGrad(scans,vec3(q*.45,0.),ux*.45,uy*.45).rgb;
			fc=textureGrad(form,vec3(q*.45,0.),ux*.45,uy*.45).rgb;
		}
		finish=mix(coarse*vec3(.86,1.05,1.7),flaked*vec3(.98,1.02,1.25),scab);
		slope=mix(fc.rg*2.-1.,(ff.gr*2.-1.)*1.5,scab);
		rough=mix(fc.b,ff.b,scab);
		// The last of the black topsides and the red bottom paint.
		float coat=smoothstep(.62,.74,flaked.b*2.2+.62*broad+.25*run-.62*wear+.12*own)*(1.-wear);
		vec3 paint=mix(vec3(.115,.034,.024),vec3(.030,.031,.034),smoothstep(9.5,9.8,metres.y+.3*fine));
		finish=mix(finish,paint*(.7+.9*fine),coat*.85);
		// Thin metal around the holes is darker and flakes off in layers.
		finish*=mix(1.,.50+.4*fine,smoothstep(.55,1.,wear));
		finish*=.80+.40*own;
		vec2 seam=vec2(fract((metres.x+shift)/5.5)*5.5,fract(metres.y/1.30)*1.30);
		seam=mix(seam,seam-vec2(5.5,1.30),step(vec2(2.75,.65),seam));
		// Water hangs below a lap and stains it.
		float lap=(1.-smoothstep(.0,.02+footprint,abs(seam.y)));
		finish*=1.-.45*lap*(1.-.5*close);
		finish*=1.-.28*(1.-smoothstep(0.,.30,-seam.y))*step(seam.y,0.)*(.4+run);
		slope.y+=1.3*lap*close*sign(seam.y);
		finish*=1.-.35*(1.-smoothstep(.0,.014+footprint,abs(seam.x)));
		// Two rows of rivets on both sides of a seam.
		float rows=min(abs(abs(seam.y)-.045),abs(abs(seam.y)-.115));
		float cols=min(abs(abs(seam.x)-.045),abs(abs(seam.x)-.115));
		vec2 head=vec2((fract(metres.x/.105)-.5)*.105,(fract(metres.y/.105)-.5)*.105);
		vec2 d=abs(seam.y)<.16?vec2(head.x,rows*sign(abs(seam.y)-.08)):vec2(cols*sign(abs(seam.x)-.08),head.y);
		float frame=(fract(metres.x/.76)-.5)*.76;
		if(abs(seam.y)>=.16&&abs(seam.x)>=.16)d=vec2(frame,head.y);
		float dome=1.-smoothstep(.010,.018,length(d));
		dome*=close*(1.-smoothstep(.45,.9,wear))*step(.12,hash(floor(metres/.105)+plate));
		slope+=dome*d*95.;
		finish*=1.+.30*dome;
		finish*=1.-.35*close*(1.-smoothstep(.016,.030,length(d)))*(1.-dome);
	}
	else if(k==STEEL){
		vec3 coarse=texture(scans,vec3(metres*.45,0.)).rgb;
		vec3 flaked=texture(scans,vec3(metres.yx*.8,1.)).rgb;
		vec3 ff=texture(form,vec3(metres.yx*.8,1.)).rgb;
		float scab=smoothstep(.3,.7,broad*.6+.5*fine);
		finish=mix(coarse*vec3(.80,1.05,1.75),flaked*vec3(.92,1.0,1.2),scab)*(.72+.5*run);
		finish*=mix(1.,.62,wear);
		slope=(ff.gr*2.-1.)*1.6;
		rough=ff.b;
	}
	else if(k==PAINT||k==SHEET||k==RIBBED||k==FLUTED){
		// The tint is the paint. It fails along drips and near the ground.
		vec3 scan=texture(scans,vec3(metres*.5,2.)).rgb;
		vec3 f=texture(form,vec3(metres*.5,2.)).rgb;
		vec3 rust=texture(scans,vec3(metres.yx*.8,1.)).rgb*vec3(.95,1.05,1.2);
		float left=pow(scan.b*5.,.42)+.24*(broad-.5);
		float stress=wear*.72-.02+.40*(run-.45)*upright+.25*wear*(1.-smoothstep(0.,1.2,local.y));
		float bare=1.-smoothstep(stress-.12,stress+.10,left);
		finish=.5*tint*(k==SHEET||k==RIBBED?.62+.5*fine:.80+.32*fine);
		finish=mix(finish,finish*vec3(.72,.47,.32),smoothstep(stress+.45,stress,left)*min(1.,wear*1.8));
		finish*=1.-.30*smoothstep(.5,.8,run)*upright;
		finish=mix(finish,rust,bare);
		metal=k==SHEET||k==RIBBED?.55*(1.-bare):0.;
		rough=mix(k==SHEET||k==RIBBED?.42+.3*fine:.58+.2*fine,f.b,bare);
		slope=(f.rg*2.-1.)*mix(.35,1.4,bare);
		if(k>=RIBBED){
			// The waves of corrugated sheets are too many to model.
			float pitch=k==RIBBED?.25:.076;
			float turn=metres.x*6.28319/pitch;
			float seen=1.-smoothstep(.2,.52,length(vec2(ux.x,uy.x))/pitch);
			slope.x+=.42*seen*sin(turn);
			finish*=1.-seen*.16*(1.-cos(turn));
		}
	}
	else if(k==WOOD||k==ROPE){
		vec2 q=metres*vec2(1.35,.62);
		vec3 scan=texture(scans,vec3(q,3.)).rgb;
		vec3 f=texture(form,vec3(q,3.)).rgb;
		// Sun and salt turn timber silver. Wet feet stay brown.
		finish=mix(scan*vec3(1.75,1.30,.92),vec3(dot(scan,vec3(.3,.5,.2)))*vec3(2.05,1.98,1.85),wear)*tint*(.68+.62*broad);
		finish*=.80+.4*run;
		slope=(f.rg*2.-1.)*1.5;
		rough=.62+.35*f.b;
	}
	else if(k==CEMENT){
		// Two layings of the scan hide its repeat along a tunnel.
		float other=smoothstep(.42,.58,broad);
		vec2 q=metres*.33,r=metres.yx*vec2(.27,-.27)+.37;
		vec3 scan=mix(texture(scans,vec3(q,4.)).rgb,texture(scans,vec3(r,4.)).rgb,other);
		vec3 f=mix(texture(form,vec3(q,4.)).rgb,texture(form,vec3(r,4.)).rgb,other);
		finish=scan*tint*vec3(1.16,1.10,1.02)*(.85+.3*fine);
		// Rain washes soot and algae down from every edge.
		float stain=smoothstep(.45,.78,run)*upright*(.35+.65*wear);
		finish*=mix(vec3(1.),vec3(.42,.42,.37),stain);
		finish=mix(finish,finish*vec3(.55,.62,.42),wear*smoothstep(.5,.85,broad)*.7);
		slope=(f.rg*2.-1.)*1.4;
		rough=f.b;
	}
	else if(k==WHITEWASH||k==BRICK){
		vec3 scan=texture(scans,vec3(metres*.42,5.)).rgb;
		vec3 f=texture(form,vec3(metres*.42,5.)).rgb;
		float light=dot(scan,vec3(.3,.6,.1));
		float sound=smoothstep(.05+.07*wear,.09+.12*wear,light+.07*(broad-.5));
		// Where the coat is gone the masonry shows in courses.
		vec2 stone=vec2(metres.x+.21*step(.5,fract(metres.y/.44)),metres.y)/vec2(.42,.22);
		vec2 joint=abs(fract(stone)-.5)*vec2(.42,.22);
		float mortar=smoothstep(.0,.012+footprint,min(.21-joint.x,.11-joint.y));
		vec3 body=mix(vec3(.30,.27,.22),mix(vec3(.17,.125,.10),vec3(.27,.20,.15),hash(floor(stone))),mortar);
		vec3 coat=tint*.5*mix(.72,1.05,smoothstep(.1,.42,light));
		coat*=mix(vec3(1.),vec3(.66,.60,.50),smoothstep(.5,.85,run)*upright*(.25+wear));
		finish=mix(body*(.7+.6*fine),coat,sound);
		slope=(f.rg*2.-1.)*mix(1.5,.75,sound);
		// Even under paint the courses can be felt.
		slope.y+=.35*close*(1.-mortar)*sign(fract(stone.y)-.5);
		rough=mix(.95,.72,sound);
	}
	else if(k==GLASS){
		// A dark room behind an old pane.
		float film=smoothstep(.35,.8,broad+.3*fine-.2);
		finish=mix(vec3(.012,.015,.017),vec3(.16,.15,.13),film*.6*wear);
		rough=mix(.06,.6,film*wear);
		glow=.5*tint*vec3(1.,.62,.30)*dusk*2.2*(1.-wear);
	}
	else if(k==BRINE){
		// Still water, coloured by what lives in it, inside a rim of crust.
		float crust=smoothstep(.42,.60,wear+.5*(fine-.5)+.3*(broad-.5));
		finish=mix(tint*.5*(.75+.5*broad),vec3(.70,.66,.62)*(.75+.4*fine),crust);
		rough=mix(.05,.8,crust);
	}
	else if(k==LAMP){
		finish=vec3(.55,.60,.58);
		rough=.08;
		glow=tint*vec3(1.,.86,.62)*mix(.04,9.,dusk);
	}
	else finish=sand*tint*(.74+.52*fine)*(.86+.28*broad);

	// Blown sand and salt lie on ledges.
	if((k<SALT||k>=ROPE)&&k!=BRINE&&k!=LAVA&&k!=BASALT){
		float dust=smoothstep(.55,.95,up.y)*(k==PLATE?.34:.62)*smoothstep(.02,.3,open);
		dust*=.25+1.05*smoothstep(.25,.75,fine);
		finish=mix(finish,sand*.82,clamp(dust,0.,.8));
		rough=mix(rough,.95,dust);
		metal*=1.-dust;
	}

	if(!solid_rock&&k!=SAND&&k!=LAMP&&k!=BRINE){
		// The scans carry their relief along U and V.
		vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
		float turn=sign(ux.x*uy.y-ux.y*uy.x);
		vec3 t=(dx*uy.y-dy*ux.y)*turn,b=(dy*ux.x-dx*uy.x)*turn;
		NORMAL=normalize(NORMAL+slope.x*t/max(1e-7,length(t))+slope.y*b/max(1e-7,length(b)));
	}

	// Brine lies level in its pans, and glass is never buried.
	if(k!=BRINE&&k!=LAMP&&k!=GLASS){
		vec3 face=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
		settle(finish,rough,face,texture(grain,world.xz*.31).r,fine,bright,within*smoothstep(-.05,.1,hole_at(world.xz)));
		NORMAL=normalize(mat3(VIEW_MATRIX)*face);
		metal*=step(.3,over);
	}

	ALBEDO=finish*mix(.72,1.,open)*cloudy;
	AO=open;
	EMISSION=glow;
	METALLIC=metal;
	ROUGHNESS=clamp(rough,.06,1.);
	// The colour of the brine has to hold against the sky at a rider's height.
	SPECULAR=k==BRINE?.16:.35;
}
