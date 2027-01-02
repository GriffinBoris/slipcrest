shader_type spatial;
render_mode cull_disabled,world_vertex_coords;
// The far form of a plant: one card that always faces the camera. It blends two
// of eight stored sides, shifts them by their stored depth and lights them with
// their stored normals. See tools/stand_bake.gd.
// Every view is stored square, but low plants are drawn wide.
uniform sampler2DArray paint : source_color,repeat_disable,filter_linear_mipmap_anisotropic;
uniform sampler2DArray form : repeat_disable,filter_linear_mipmap;
uniform float far_scale=1.;
uniform float nearness=1.;
uniform bool shadow_card=false;
#define THIN_LEAVES
#define CROWN_CARD
#define SUN_GAIN clamp(crown_gain/max(.02,ATTENUATION),0.,1.)
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/tracks.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
uniform bool trampled=false;   // Small plants that tires ride down, as in foliage.gdshader
varying flat vec3 side;
varying flat vec3 front;
varying flat vec4 pick;    // two sides, the view from above, share of the second side
varying flat vec4 turn;    // sine and cosine from each side to the camera
varying flat vec4 frame;   // plant, neighbours, stretch
varying flat vec4 blend;   // above, share of the far form, rise of the view, width over height
varying flat float kept;   // from one down to zero at the end of its range
varying flat float plain;   // small on screen: one side per pixel is enough
varying vec2 at;

void vertex(){
	int id=int(INSTANCE_CUSTOM.x+.5);
	vec4 size=FORM_SIZE[id];
	vec3 root=MODEL_MATRIX[3].xyz;
	vec3 dx=MODEL_MATRIX[0].xyz,dz=MODEL_MATRIX[2].xyz;
	vec3 eye=MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float d=distance(root.xz,eye.xz);
	plain=id>=8 || d>170.?1.:0.;
	float take=handover(d,INSTANCE_CUSTOM.z*nearness*(shadow_card?SHADOW_SHARE:1.));
	// Each plant is gone at a distance of its own, and thins out on the way there.
	kept=1.-smoothstep(.72,1.,d/(INSTANCE_CUSTOM.w*far_scale));
	if(shadow_card)kept*=step(d,150.);
	vec3 up=vec3(0.,1.,0.);
	vec2 stretch=vec2(length(dx),MODEL_MATRIX[1].y);
	VERTEX=root-vec3(0.,300.,0.);
	if(trampled && take>0. && kept>0.){
		stretch*=flattened(ridden_down(root.xz,.3*stretch.x));
		if(stretch.y<=0.)kept=0.;
	}
	if(take>0. && kept>0.){
		vec3 middle=root+up*(size.y*stretch.y);
		vec3 toward=shadow_card?key_ray:unit(eye-middle,up);
		front=unit(vec3(toward.x,0.,toward.z),vec3(0.,0.,1.));
		side=vec3(front.z,0.,-front.x);
		float above=smoothstep(.50,.88,toward.y);
		vec3 slid=vec3(0.);
		if(shadow_card){
			// Slide down the ray: the ground shadow stays put, and the card no
			// longer cuts a bright seam through the crown it belongs to.
			slid=key_ray*(.8*size.x*stretch.x);
			above=0.;
		}
		float azimuth=atan(dot(front,dx),dot(front,dz))*(8./TAU)+8.;
		float first=floor(azimuth);
		float share=azimuth-first;
		float a=share*TAU/8.,b=(share-1.)*TAU/8.;
		pick=vec4(size.w+mod(first,8.),size.w+mod(first+1.,8.),size.w+8.,shadow_card?step(.5,share):smoothstep(.36,.64,share));
		turn=vec4(sin(a),cos(a),sin(b),cos(b));
		frame=vec4(INSTANCE_CUSTOM.xy,stretch);
		blend=vec4(above,take,clamp(toward.y/max(.2,length(toward.xz)),-.4,.8),size.x*stretch.x/max(.001,size.z*stretch.y));
		float t=UV.y;
		int row=int(t*3.+.5);
		vec4 hull=FORM_HULL[id];
		float wide=id<8?hull[row]:max(max(hull.x,hull.y),max(hull.z,hull.w));
		at=vec2(UV.x*mix(wide,1.,above),1.-2.*t);
		vec3 rise=unit(mix(up,cross(toward,side),above),up);
		vec3 off=side*(at.x*size.x*stretch.x)+rise*(at.y*mix(size.z*stretch.y,size.x*stretch.x,above));
		off+=middle-root;
		VERTEX=root+off+plant_sway(id,root,off)-slid;
		NORMAL=front;
		rim_visibility=ridge_visibility(VERTEX,max(0.,VERTEX.y-root.y));
		COLOR=vec4(COLOR.rgb*mix(1.,.80,drenched(root.xz,150.)),1.);
	}
}

// Follow the view ray from the card to the stored surface once. A wide, low
// plant seen from below would leave its own view, so the vertical step is small.
vec2 shifted(float layer,vec2 swing){
	vec2 uv=vec2(at.x*swing.y,at.y);
	float z=texture(form,vec3(.5+.5*uv.x,.5-.5*uv.y,layer)).b*2.-1.;
	float s=(z+at.x*swing.x)/swing.y;
	uv=vec2(at.x*swing.y+s*swing.x,at.y+z*clamp(blend.z*blend.w,-.3,.3));
	return vec2(.5+.5*uv.x,.5-.5*uv.y);
}

void fragment(){
	if(screen_door(FRAGCOORD.xy)>=blend.y)discard;
	if(shadow_card){
		ALPHA=texture(paint,vec3(.5+.5*at.x,.5-.5*at.y,pick.w<.5?pick.x:pick.y)).a;
		ALPHA_SCISSOR_THRESHOLD=mix(1.01,.4,kept);
	}else{
		int id=int(frame.x+.5);
		vec2 dx=dFdx(at)*.5,dy=dFdy(at)*.5;
		// A close tree blends both sides. Elsewhere each pixel takes one of them.
		bool small=plain>.5;
		float mixed=small?step(screen_door(FRAGCOORD.yx+17.),pick.w):pick.w;
		vec4 swing=turn;
		float layer=pick.x;
		if(small && mixed>.5){
			layer=pick.y;
			swing.xy=turn.zw;
		}
		vec2 ua=small?vec2(.5+.5*at.x,.5-.5*at.y):shifted(layer,swing.xy);
		vec4 tone=textureGrad(paint,vec3(ua,layer),dx,dy);
		vec3 shape=textureGrad(form,vec3(ua,layer),dx,dy).rgb*2.-1.;
		vec3 n=(side*swing.y+front*swing.x)*shape.x+(front*swing.y-side*swing.x)*sqrt(max(0.,1.-dot(shape.xy,shape.xy)))+vec3(0.,shape.y,0.);
		float depth=shape.z;
		if(!small && pick.w>.001){
			vec2 ub=shifted(pick.y,turn.zw);
			vec4 other=textureGrad(paint,vec3(ub,pick.y),dx,dy);
			shape=textureGrad(form,vec3(ub,pick.y),dx,dy).rgb*2.-1.;
			vec3 m=(side*turn.w+front*turn.z)*shape.x+(front*turn.w-side*turn.z)*sqrt(max(0.,1.-dot(shape.xy,shape.xy)))+vec3(0.,shape.y,0.);
			// Where only one side has a leaf, its colour and normal count.
			float share=clamp(pick.w*other.a/max(.001,mix(tone.a,other.a,pick.w)),0.,1.);
			tone=vec4(mix(tone.rgb,other.rgb,share),mix(tone.a,other.a,pick.w));
			n=mix(n,m,share);
			depth=mix(depth,shape.z,share);
		}
		vec4 size=FORM_SIZE[id];
		vec3 local=side*(at.x*size.x*frame.z)+front*(depth*size.x*frame.z);
		local.y=(size.y+at.y*size.z)*frame.w;
		if(blend.x>.001){
			vec3 dir=side*at.x+front*at.y;
			// The stored view from above has north at the top of the plant itself.
			vec2 q=vec2(dir.x,dir.z);
			vec3 dx3=side*turn.y+front*turn.x,dz3=front*turn.y-side*turn.x;
			float az=(pick.x-size.w)*TAU/8.;
			vec3 ox=dx3*cos(az)+dz3*sin(az);
			vec3 oz=dz3*cos(az)-dx3*sin(az);
			vec2 uv=vec2(.5+.5*dot(dir,ox),.5+.5*dot(dir,oz));
			vec4 top=textureGrad(paint,vec3(uv,pick.z),dx,dy);
			shape=textureGrad(form,vec3(uv,pick.z),dx,dy).rgb*2.-1.;
			vec3 m=ox*shape.x+vec3(0.,sqrt(max(0.,1.-dot(shape.xy,shape.xy))),0.)-oz*shape.y;
			tone=mix(tone,top,blend.x);
			n=mix(n,m,blend.x);
			local=mix(local,vec3(dir.x,0.,dir.z)*size.x*frame.z+vec3(0.,(size.y+shape.z*size.z)*frame.w,0.),blend.x);
		}
		crown_gain=crown_sun(id,local,frame.zw,frame.y,key_ray);
		if(!small){
			// The boughs of a close tree shade each other. Follow the sun over the
			// stored depth of the side that shows here.
			swing=pick.w<.5?turn.xyxy:turn.zwzw;
			vec3 across=side*swing.y+front*swing.x,out_of=front*swing.y-side*swing.x;
			vec3 ray=vec3(dot(key_ray,across)/(size.x*frame.z),key_ray.y/(size.z*frame.w),dot(key_ray,out_of)/(size.x*frame.z));
			float hid=0.;
			for(int i=1;i<3;i++){
				vec3 q=vec3(at,depth)+ray*float(i)*.85;
				hid=max(hid,smoothstep(.03,.17,textureLod(form,vec3(.5+.5*q.x,.5-.5*q.y,pick.w<.5?pick.x:pick.y),1.5).b*2.-1.-q.z)*(1.1-.25*float(i)));
			}
			crown_gain*=1.-.80*hid*(1.-blend.x);
		}
		ALBEDO=bounded(tone.rgb*COLOR.rgb);
		NORMAL=unit(mat3(VIEW_MATRIX)*n,VIEW);
		ROUGHNESS=.86;
		SPECULAR=.08;
		ALPHA=tone.a;
		// Small mips average thin twigs with the gaps between them. A lower
		// threshold there keeps the outline as wide as the plant.
		float texel=length(vec2(length(dx),length(dy)))*float(textureSize(paint,0).x);
		ALPHA_SCISSOR_THRESHOLD=mix(1.01,mix(.44,.26,smoothstep(1.2,9.,texel)),kept);
	}
}
