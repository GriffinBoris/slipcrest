extends SceneTree
# Use game lighting and models for the library covers, in a separate viewport.
const UI = preload("res://src/ui.gd")
var game
var canvas: SubViewport
var overlay
var lens: Camera3D
var card := ""
var art_size := Vector2i.ZERO


func _initialize():
	call_deferred("capture")


func title():
	if card == "hero" or card == "shot":
		return
	var portrait := card == "portrait"
	var logo := card == "logo"
	var w := art_size.x
	var h := art_size.y
	if not logo:
		if portrait:
			overlay.gradient(0, 0, w, h * .40, Color("0a162bd9"), Color("0a162b00"), false)
		else:
			overlay.gradient(0, 0, w * .68, h, Color("06121cf5"), Color("06121c00"))
	var target := w * (.76 if portrait or logo else .355)
	var px := int(target * 151. / 513.)
	var x := w * (.033 if not portrait else .06)
	var y := h * (.287 if portrait else .65)
	if logo:
		y = h * .84
	overlay.mark(x + px * .14, y - px * .965, px * .0098)
	overlay.txt(
		Vector2(x + px * .88, y - px * .78),
		"OFF-ROAD    /    FREE RIDE",
		int(px * .153),
		UI.PAPER,
		overlay.body
	)
	overlay.txt(Vector2(x, y), "SLIPCREST", px, UI.PAPER, UI.DISPLAY)
	overlay.slash(x + px * .05, y + px * .092, px * .66, px * .047, UI.ORANGE, px * .042)
	overlay.slash(x + px * .74, y + px * .092, px * 2.89, px * .047, Color("ffffff6f"), px * .042)


func snap(name: String, size: Vector2i, aim: Vector3, ray: Vector3, fov: float, shift: float = 0.):
	card = name
	art_size = size
	canvas.size = art_size
	canvas.transparent_bg = card == "logo"
	lens.cull_mask = 0 if card == "logo" else 1 | 2 | 8 | 16
	lens.fov = fov
	lens.position = aim + ray
	lens.look_at(aim)
	lens.rotate_y(shift)
	overlay.queue_redraw()
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var raster := canvas.get_texture().get_image()
	raster.convert(Image.FORMAT_RGBA8 if card == "logo" else Image.FORMAT_RGB8)
	print(name, " ", size, " ", raster.save_png("res://art/" + card + ".png"))


func tick(times: int, steer := 0., pitch := 0., roll := 0.):
	for i in times:
		game.advance(1. / 120., [[1., 0., steer, pitch, roll, false], [1., 0., 0., 0., 0., false]])
		if i % 2 == 0:
			game.update_scene(1. / 60.)


func capture():
	var icon: Image = preload("res://assets/mark.svg").get_image()
	icon.save_png("res://art/icon.png")
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.layout = 1
	game.selection = [2,3]
	game.builds[0][2][0] = 1
	game.launch()
	game.set_process(false)
	for view in game.views:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	canvas = SubViewport.new()
	canvas.world_3d = root.world_3d
	root.add_child(canvas)
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	canvas.msaa_3d = Viewport.MSAA_4X
	lens = Camera3D.new()
	canvas.add_child(lens)
	lens.current = true
	lens.far = 5400
	overlay = UI.new()
	canvas.add_child(overlay)
	overlay.draw.connect(title)
	tick(221)
	var p: Vector3 = game.riders[0].p
	await snap("hero", Vector2i(1920, 620), p + Vector3.UP * .15, Vector3(4.15, .67, 5.84), 29., .405)
	await snap("landscape", Vector2i(920, 430), p + Vector3.UP * .18, Vector3(3.38, .72, 5.55), 34., .306)
	game.selection = [0,3]
	game.garage()
	game.launch()
	for view in game.views:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tick(427)
	tick(56, .24, -.48, .74)
	p = game.riders[0].p
	await snap("portrait", Vector2i(600, 900), p + Vector3.UP * .81, Vector3(-2.12, -.38, 3.91), 46.)
	await snap("logo", Vector2i(1024, 340), p, Vector3(2., 0., 2.), 36.)
	game.free()
	canvas.free()
	await create_timer(.32).timeout
	quit()
