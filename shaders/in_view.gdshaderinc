// Projection of the perspective frustum onto the XZ plane, expressed
// as a conservative wedge. No terrain height is assumed. For a camera
// looking almost straight up or down the wedge can cover everything.
bool outside_view(vec2 rel,float margin,mat4 cam,mat4 proj){
	if(proj[3][3]!=0.)return false;
	vec2 center=-cam[2].xz;
	vec2 extent_x=cam[0].xz/proj[0][0];
	vec2 extent_y=cam[1].xz/proj[1][1];
	// Off-axis projections may put the eye outside a centred wedge.
	// Expand both screen half-axes to enclose the shifted rectangle.
	extent_x*=1.+abs(proj[2][0]);
	extent_y*=1.+abs(proj[2][1]);
	float sq=dot(center,center);
	if(sq<.00001)return false;
	vec2 along=center*inversesqrt(sq);
	vec2 axis=vec2(-along.y,along.x);
	float ahead=dot(center,along)-abs(dot(extent_x,along))-abs(dot(extent_y,along));
	if(ahead<=.0001)return false;
	float width=abs(dot(extent_x,axis))+abs(dot(extent_y,axis));
	float depth=dot(rel,along);
	float side=abs(dot(rel,axis));
	return side*ahead-depth*width>margin*length(vec2(ahead,width));
}
