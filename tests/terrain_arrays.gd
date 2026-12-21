extends SceneTree

# Run with graphics to verify both independent texture arrays, including the
# borrowed samples on seams and reuse of a layer after a full window's travel.
const Game = preload("res://src/main.tscn")
const Field = preload("res://src/field.gd")
var failures := 0
var checks := 0


func _initialize():
	run.call_deferred()


func check(field: Field, pos: Vector2i, point: Vector2i, cut: float, compaction: float):
	var i := Field.slot(pos)
	var h := field.cuts.get_layer_data(i).get_pixelv(point).r
	var d := field.density.get_layer_data(i).get_pixelv(point).r
	checks += 1
	if absf(h - cut) > .000001 or absf(d - compaction) > .005:
		failures += 1
		printerr("FAIL ", pos, " ", point, " cut ", h, " compaction ", d)


func run():
	if DisplayServer.get_name() == "headless":
		printerr("Run this test with a graphics device")
		quit(2)
		return
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.layout = 1
	g.launch()
	g.set_process(false)
	var s = g.sand
	s.add(Vector2i.ZERO, -.017, .67, false)
	s.add(Vector2i.LEFT, .06, 0., false)
	for field in g.fields:
		field.sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	for field in g.fields:
		check(field, Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
		check(field, Vector2i.LEFT, Vector2i(128, 0), -.017, .67)
		check(field, Vector2i.UP, Vector2i(0, 128), -.017, .67)
		check(field, -Vector2i.ONE, Vector2i(128, 128), -.017, .67)
		check(field, Vector2i.LEFT, Vector2i(127, 0), .06, 0.)
	s.dirty.clear()
	g.fields[0].sync(Vector3(Field.W * Field.Sand.SPAN, 0., 0.))
	await process_frame
	await RenderingServer.frame_post_draw
	check(g.fields[0], Vector2i(Field.W, 0), Vector2i.ZERO, 0., 0.)
	check(g.fields[1], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	g.fields[0].sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	check(g.fields[0], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	print("Terrain arrays: %d checks, %d failures" % [checks, failures])
	g.free()
	await create_timer(.3).timeout
	quit(1 if failures else 0)
