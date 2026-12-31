// Relief from ten metres to the horizon. Every tile holds gradients or a normal
// in RG, the shade of the ground in B and the open sky in A. It lies on the
// ground at three sizes that share no multiple and mean the same at every
// distance, so all that fades on approach is what a pixel cannot hold.
uniform sampler2D drift_map : repeat_enable, filter_linear_mipmap_anisotropic;  // tools/drifts.py
uniform sampler2D slide_map : repeat_enable, filter_linear_mipmap_anisotropic;

struct Drift {
	float shade;  // Lighter or darker than the mean.
	vec3 lean;    // Leans the normal in the world.
	float shut;   // How much of the sky the relief hides.
};
// Broken rock is told by its dark joints, the open sky, and not by its stains.
float relief_tone(vec4 t,float mean,float way){return way>0.?.45*(t.b-mean)+.24*(t.a-.81):t.b-mean;}
vec4 relief_layer(sampler2D map,vec2 at,vec2 dx,vec2 dy,float size,vec2 turn){
	mat2 m=mat2(turn,vec2(-turn.y,turn.x));
	vec4 t=textureGrad(map,m*at/size,m*dx/size,m*dy/size);
	return vec4((t.rg-.5)*m,t.ba);
}
// Open ground, in any axes. `mean` is the average shade of the tile, and `way` is
// one for a tile of normals and minus one for gradients. The joints of rock would be
// wide smears between the stones at arm's length, so they come up over a long way.
Drift open_relief(sampler2D map,vec2 at,vec2 dx,vec2 dy,float dist,vec3 size,mat2 axes,float mean,float way){
	vec4 sum=vec4(0.);
	float near=(way>0.?mix(.25,1.,smoothstep(2.,24.,dist)):1.)*(1.-smoothstep(160.,260.,dist));
	if(near>0.){
		vec4 t=relief_layer(map,at,dx,dy,size.x,vec2(.990,.141));
		sum+=near*vec4(t.rg,.8*relief_tone(t,mean,way),.6*(1.-t.a));
	}
	vec4 t=relief_layer(map,at,dx,dy,size.y,vec2(.988,-.156));
	sum+=vec4(.85*t.rg,.8*relief_tone(t,mean,way),.5*(1.-t.a));
	t=relief_layer(map,at,dx,dy,size.z,vec2(1.,0.));
	sum+=vec4(.7*t.rg,relief_tone(t,mean,way),.4*(1.-t.a));
	vec2 lean=way*(axes*sum.rg);
	return Drift(sum.b,vec3(lean.x,0.,lean.y),sum.a);
}
// A slope too steep to be seen from above. The tile follows it in height, and one
// of sixteen fixed lines to the side: measured along the true contour, a face
// that turns a little far from the middle of the map would shear it into swirls.
// `along` is the length of the face for each metre of height, up in a tile of
// normals and down in one of gradients.
Drift face_relief(sampler2D map,vec3 p,vec2 dx,vec2 dy,vec2 vertical,vec3 up,float dist,vec2 size,float along,float mean,float way){
	along*=way;
	vec2 fall=up.xz/max(.001,length(up.xz));
	float turn=atan(fall.y,fall.x)*16./TAU,line=floor(turn),part=smoothstep(.3,.7,turn-line);
	// The joints of a rock face are as true at arm's length. Sand has its grains there.
	// Its large slabs only cross the small ones like a double exposure close by.
	float wide=way>0.?mix(.3,1.,smoothstep(12.,70.,dist)):1.;
	Drift d=Drift(0.,vec3(0.),0.);
	for(int i=0;i<2;i++){
		float w=i==0?1.-part:part;
		if(w<=0.)continue;
		float k=line+float(i),angle=k*TAU/16.;
		vec2 level=vec2(-sin(angle),cos(angle));
		vec2 uv=vec2(dot(p.xz,level),along*p.y);
		vec2 gx=vec2(dot(dx,level),along*vertical.x),gy=vec2(dot(dy,level),along*vertical.y);
		// The first line and the last are the same one.
		float own=mod(k,16.);
		vec4 a=textureGrad(map,uv/size.x+.31*own,gx/size.x,gy/size.x),b=textureGrad(map,uv/size.y+.17*own,gx/size.y,gy/size.y);
		vec2 g=a.rg-.5+wide*(b.rg-.5);
		d.lean+=w*(way*vec3(level.x*g.x,0.,level.y*g.x)-vec3(fall.x*g.y,0.,fall.y*g.y));
		d.shade+=w*(.8*relief_tone(a,mean,way)+wide*relief_tone(b,mean,way));
		d.shut+=w*(.6*(1.-a.a)+.6*wide*(1.-b.a));
	}
	return d;
}
