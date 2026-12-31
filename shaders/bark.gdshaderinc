// Scanned bark with its own depth. The plates stand out of the trunk by up to
// `deep` metres: the view ray stops at the first one it meets, and the sun ray
// from there may meet another. Farther off only the normals and the cracks stay.
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;

struct Bark{vec2 uv;vec3 normal;float sun;float open;};

Bark bark_at(vec2 uv,float layer,vec2 dx,vec2 dy,vec3 at,vec3 px,vec3 py,vec3 n,vec3 view,vec3 sun,float deep){
	Bark b=Bark(uv,n,1.,1.);
	vec3 a=cross(py,n),c=cross(n,px);
	float area=dot(px,a);
	area=(area<0.?-1.:1.)*max(abs(area),1e-12);
	// How the picture runs over the trunk, per metre.
	vec3 across=(a*dx.x+c*dy.x)/area,down=(a*dx.y+c*dy.y)/area;
	float near=1.-smoothstep(5.,11.,length(at));
	if(near>0.){
		deep*=near;
		vec3 ray=-view/max(.22,dot(view,n));
		vec2 slide=vec2(dot(ray,across),dot(ray,down))*deep*.1;
		float level=1.,h=textureGrad(estuary_map,vec3(uv,layer+1.),dx,dy).b,past=0.;
		for(int i=0;i<10 && h<level;i++){
			past=level-h;
			level-=.1;
			uv+=slide;
			h=textureGrad(estuary_map,vec3(uv,layer+1.),dx,dy).b;
		}
		float over=h-level;
		b.uv=uv-slide*(over/max(.001,over+past));
		vec3 beam=sun/max(.30,dot(sun,n));
		vec2 climb=vec2(dot(beam,across),dot(beam,down))*deep*.09;
		h=textureGrad(estuary_map,vec3(b.uv,layer+1.),dx,dy).b;
		float block=0.;
		for(int i=1;i<5;i++)block=max(block,textureGrad(estuary_map,vec3(b.uv+climb*float(i),layer+1.),dx,dy).b-h-.09*float(i));
		b.sun=1.-near*smoothstep(.02,.16,block)*.85;
	}
	vec4 relief=textureGrad(estuary_map,vec3(b.uv,layer+1.),dx,dy);
	b.normal=normalize(n+2.3*(across/max(length(across),1e-6)*(relief.x-.5)+down/max(length(down),1e-6)*(relief.y-.5)));
	b.open=mix(.30,1.,smoothstep(.16,.58,relief.b))*(.45+.55*relief.a);
	return b;
}
vec3 bark_pigment(vec4 plate,vec3 tint,float open){
	vec3 ratio=clamp(plate.rgb/.42,vec3(.35),vec3(1.96));
	return tint*ratio*ratio*(.38+.72*open);
}
