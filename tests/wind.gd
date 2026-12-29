extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var DropsApi = load("res://src/gameplay/Drops.cs")
# Reproduce the distant shadow pattern in the top rider's view, then isolate
# the sun pass and verify that gusts move independently of the camera.
var game
var failed := false


func _initialize():
	play.call_deferred()


func frame() -> Image:
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image, rect: Rect2i) -> float:
	var sum := 0.
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			sum += absf(a.get_pixel(x, y).g - b.get_pixel(x, y).g)
	return 255. * sum / (rect.get_area() * .25)


# In Launch Valley a coarser shadow mesh used to draw a comb across
# sunlit sand. Move just the streaming origin, leaving camera, rider
# and sun fixed. Compare the same bare patch in each capture.
func check_sand():
	game.garage()
	game.layout = 0
	game.selection = [0,1]
	game.world_seed = 0
	game.sand.reseed(0)
	game.site = 0
	game.launch()
	game.ui.visible = false
	game.prefs.scale = .85
	game.resize()
	game.riders[0].spawn(Vector2.ZERO)
	game.cameras[0].initialized = false
	game.update_scene(0.)
	var field = game.fields[0]
	var region := Rect2i(1450,481,450,179)
	var first := await frame()
	field.caster.visible = false
	var off := await frame()
	field.caster.visible = true
	field.sync(game.riders[0].p+Vector3(.195,0.,.07))
	var moved := await frame()
	var change := difference(first,moved,region)
	var marks := 0
	for y in range(region.position.y,region.end.y):
		for x in range(region.position.x,region.end.x):
			if off.get_pixel(x,y).g-first.get_pixel(x,y).g>15./255.:
				marks += 1
	var fraction := float(marks)/region.get_area()
	print("Sand shadow outliers ",fraction,"  scrolling difference ",change)
	failed = failed or fraction>.01 or change>2.
	for kind in ["palm","tree","bush"]:
		var material: ShaderMaterial = game.life.meshes[kind].mesh.surface_get_material(1)
		var atlas: Texture2D = material.get_shader_parameter("sprays")
		if atlas.get_size()!=Vector2(2048,2048) or not atlas.get_image().has_mipmaps():
			printerr("Missing foliage mipmaps for ",kind)
			failed = true


func play():
	root.size = Vector2i(1920, 1080)
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.layout = 2
	game.selection = [2, 3]
	game.builds[0][2][0] = 1
	game.world_seed = 275251
	game.sand.reseed(game.world_seed)
	game.wild = DropsApi.scout(game.sand)
	game.site = spec.DropsWild
	game.launch()
	game.set_process(false)
	var go := [1., 0., 0., 0., 0., false]
	for tick in 600:
		game.advance(1. / 120., [go, go])
		if tick % 6 == 5:
			game.update_scene(.05)
	var lit := await frame()
	if lit.get_size() != root.size or root.size != Vector2i(1920, 1080):
		printerr("Wind check requires a 1920 x 1080 framebuffer")
		quit(1)
		return
	lit.save_png("res://build/Wild-Dunes.png")
	game.desert.key.shadow_enabled = false
	var unlit := await frame()
	var distant := difference(lit, unlit, Rect2i(1220, 151, 550, 136))
	var contact := difference(lit, unlit, Rect2i(765, 205, 405, 310))
	print("Shadow difference, distant slope ", distant, " nearby ", contact)
	failed = distant > 1. or contact < .12
	game.desert.key.shadow_enabled = true
	for i in 2:
		var still := await frame()
		var area := Rect2i(0, 540 * i + 65, 1920, 356)
		var drift := difference(lit, still, area)
		game.fields[i].wind_at(game.sand.airflow(game.sand.clock + 2.))
		var moved := await frame()
		var motion := difference(still, moved, area)
		print("Viewport ", i, " paused ", drift, " blowing ", motion)
		failed = failed or motion <= drift + .018
	await check_sand()
	game.free()
	await create_timer(.2).timeout
	if not failed:
		print("WIND PASS")
	quit(1 if failed else 0)
