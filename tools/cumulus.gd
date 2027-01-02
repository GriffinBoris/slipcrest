extends SceneTree

# Bake the fair-weather sky: march real cloud volumes once, far more finely than
# a frame could afford, and store the light they return.
#
#   python3 tools/vapour.py
#   tools/godot -s tools/cumulus.gd
#   tools/godot -s tools/cumulus.gd -- thunderhead
#
# The second one bakes the cloud of a downpour the same way, see tools/thunderhead.txt.
# The plate covers the upper half of the sky, with the sun's bearing in the
# middle and more rows near the horizon. Red is sunlight at the height of the day,
# green sunlight close to sunset, blue light from the open sky and alpha the
# coverage. All of them are premultiplied and already thinned by distance.
const SIZE := Vector2i(8192,2048)
const TILE := 512

func _initialize():
	root.unfocusable=true
	bake.call_deferred()

func bake():
	var sheet:=Image.load_from_file("res://build/sky/vapour.png")
	sheet.convert(Image.FORMAT_RG8)
	var slices:Array[Image]=[]
	for z in 128:
		slices.append(sheet.get_region(Rect2i(z%16*128,z/16*128,128,128)))
	var noise:=ImageTexture3D.new()
	noise.create(Image.FORMAT_RG8,128,128,128,false,slices)
	var size:=SIZE
	var plate:="cumulus"
	for a in OS.get_cmdline_user_args():
		if a=="thunderhead":
			plate=a
			size=Vector2i(1024,1536)
		if a.begins_with("--width="):size=Vector2i(int(a.get_slice("=",1)),int(a.get_slice("=",1))*size.y/size.x)
	var whole:=size==SIZE or size==Vector2i(1024,1536)
	var view:=SubViewport.new()
	view.size=Vector2i(TILE,TILE)
	view.transparent_bg=true
	view.use_hdr_2d=true
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var pane:=ColorRect.new()
	pane.size=Vector2(TILE,TILE)
	view.add_child(pane)
	var mat:=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code=FileAccess.get_file_as_string("res://tools/%s.txt"%plate)
	mat.set_shader_parameter("vapour",noise)
	mat.set_shader_parameter("plate",Vector2(size))
	pane.material=mat
	var out:=Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	for y in range(0,size.y,TILE):
		for x in range(0,size.x,TILE):
			mat.set_shader_parameter("corner",Vector2(x,y))
			for f in 2:
				await process_frame
				RenderingServer.force_draw(false,1./30.)
			RenderingServer.force_sync()
			var part:=view.get_texture().get_image()
			part.convert(Image.FORMAT_RGBA8)
			out.blit_rect(part,Rect2i(0,0,TILE,TILE),Vector2i(x,y))
	var result:=out.save_png(("res://assets/sky/%s.png" if whole else "res://build/sky/%s.png")%plate)
	print(plate.to_upper()," ",size," ",result)
	quit(result)
