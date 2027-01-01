extends SceneTree
# Run python3 tools/ground-sources.py --coast first. The two columns per
# material become separate GPU layers. This tool runs only during asset bake.
const SIZE := 1024
const SCANS := ["brown_mud_02","leaves_forest_ground","forrest_ground_01","tree_bark_03","pine_bark","seaside_rock"]


func source(asset:String, channel:String) -> Image:
	var img := Image.load_from_file("res://build/coast/refs/"+asset+"-"+channel+".jpg")
	assert(img and img.get_width()==SIZE and img.get_height()==SIZE)
	return img


# Pale leaves in flat light come out grey, like pebbles. Give them the brown of dry ones.
func warm(img:Image):
	for y in SIZE:
		for x in SIZE:
			var col := img.get_pixel(x,y)
			var light := .3*col.r+.5*col.g+.2*col.b
			var gray := .5*clampf(1.-3.*(maxf(col.r,maxf(col.g,col.b))-minf(col.r,minf(col.g,col.b))),0.,1.)
			img.set_pixel(x,y,col.lerp(Color(1.27*light,.95*light,.60*light),gray))


func bake(atlas:Image,asset:String,row:int):
	var diffuse := source(asset,"Diffuse")
	if asset=="leaves_forest_ground": warm(diffuse)
	var normal := source(asset,"nor_gl")
	var ao := source(asset,"AO")
	var height := source(asset,"Displacement")
	var rough := source(asset,"Rough")
	var color := Vector3.ZERO
	var mean := Vector3.ZERO
	var hh := 0.
	for y in range(0,SIZE,3):
		for x in range(0,SIZE,3):
			var col := diffuse.get_pixel(x,y)
			var n := normal.get_pixel(x,y)
			var z := height.get_pixel(x,y).r
			color += Vector3(col.r,col.g,col.b)
			mean += Vector3(n.r,n.g,z)
			hh += z*z
	var count := ceili(SIZE/3.)**2
	mean /= count
	color /= count
	var span := .128 / sqrt(maxf(.0001,hh/count-mean.z*mean.z))
	print(asset," reflectance ",color," normal and height midpoint ",mean," gain ",span)
	for y in SIZE:
		for x in SIZE:
			var col := diffuse.get_pixel(x,y)
			var n := normal.get_pixel(x,y)
			var disp := height.get_pixel(x,y).r
			var h := clampf(.5+(disp-mean.z)*span,0.,1.)
			# Center around 0.42 to leave room for highlights. The shader
			# restores the albedo of the wood, wet clay or meadow separately.
			var tint := Vector3(col.r,col.g,col.b)*.42/color
			atlas.set_pixel(x,y+SIZE*row,Color(tint.x,tint.y,tint.z,rough.get_pixel(x,y).r))
			atlas.set_pixel(x+SIZE,y+SIZE*row,Color(.5+n.r-mean.x,.5-n.g+mean.y,h,ao.get_pixel(x,y).r))


func _initialize():
	var atlas := Image.create(2*SIZE,SCANS.size()*SIZE,false,Image.FORMAT_RGBA8)
	for i in SCANS.size():
		bake(atlas,SCANS[i],i)
	var error := atlas.save_png("res://assets/ground/coast.png")
	quit(0 if error==OK else 1)
