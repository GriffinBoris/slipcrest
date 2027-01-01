extends SceneTree
# Looks at what a view from below or along a hill gets wrong. A stream that comes down towards
# the eye has to show its water above the height of the eye too, in both qualities. The low dust
# of a storm must not end at an upright line in the sky. Needs a real renderer.
# godot -s tests/seen_through.gd -- [stills=folder]
const Game = preload("res://src/main.tscn")
var isle = preload("res://tests/IslandFixture.cs").new()
var g
var lens: Camera3D
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, what: String):
	checks += 1
	failures += int(not ok)
	print("ok " if ok else "FAIL ", what)


func picture(name := "") -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := lens.get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("stills=") and name != "":
			image.save_jpg("%s/%s.jpg" % [arg.trim_prefix("stills="), name], .92)
	return image


func stand(at: Vector2, heading: float, clock: float):
	g.sand.sky_offset = clock - g.sand.clock
	g.riders[0].spawn(at, heading)
	for i in 12:
		g.advance(1. / 60., [[0., 0., 0., 0., 0., false]])
		g.update_scene(1. / 60.)
		await process_frame


func look(eye: Vector3, way: Vector3):
	lens.global_transform = Transform3D(Basis(), eye).looking_at(eye + way)
	lens.fov = 65.


func apart(a: Color, b: Color) -> float:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)


# Takes the water out of the picture. Where that changes nothing there was none to see.
func streams():
	var lakes: Node3D = root.find_child("Lakes", true, false)
	for spot in [[Vector2(-194, -915), Vector2(-236, -860)], [Vector2(-177, -973), Vector2(-196, -920)]]:
		var at: Vector2 = spot[0]
		var way: Vector2 = (spot[1] - at).normalized()
		await stand(at, atan2(way.x, way.y), 900.)
		var eye := Vector3(at.x, isle.Standing(at) + 2.5, at.y)
		look(eye, Vector3(way.x, .05, way.y))
		for full in [true, false]:
			g.WaterOptics(full)
			var with: Image = await picture("stream %s %d" % [at, int(full)])
			lakes.visible = false
			var without: Image = await picture()
			lakes.visible = true
			var above := 0
			var wet := 0
			# Places along the stream that lie higher than the eye and that nothing hides.
			for along in range(20, 110, 3):
				for side in range(-14, 15, 2):
					var p := at + way * along + Vector2(way.y, -way.x) * side
					var level: float = isle.Standing(p)
					if level < eye.y + .3 or level - isle.Height(p) < .5:
						continue
					var place := Vector3(p.x, level, p.y)
					var hidden := false
					for k in range(1, 20):
						var on := eye.lerp(place, k / 20.)
						hidden = hidden or g.sand.height(on.x, on.z) > on.y
					var pixel := Vector2i(lens.unproject_position(place))
					if hidden or not Rect2i(Vector2i.ZERO, with.get_size()).grow(-2).has_point(pixel):
						continue
					above += 1
					wet += int(apart(with.get_pixelv(pixel), without.get_pixelv(pixel)) > .04)
			expect(above > 8 and wet > .8 * above, "%d of %d places of the stream above the eye show water, %s" % [wet, above, "full" if full else "light"])


# Cuts the sky into columns, so it looks out level. Clouds differ from row to row, an edge runs through all of them.
func storm():
	var at := Vector2(366, 1821)
	await stand(at, 1.9, 1630.)
	var eye := Vector3(at.x, g.sand.height(at.x, at.y) + 2.6, at.y)
	for turn in [.3, .6, 1.2, 2.7]:
		look(eye, Vector3(sin(turn), 0., cos(turn)))
		var sky: Image = await picture("storm %.1f" % turn)
		var worst := 0.
		for x in range(3, sky.get_width() - 3):
			var steps: Array[float] = []
			for y in range(8, sky.get_height() * 2 / 5, 6):
				var a := sky.get_pixel(x - 2, y)
				var b := sky.get_pixel(x + 2, y)
				steps.append(b.r + b.g + b.b - a.r - a.g - a.b)
			steps.sort()
			# What most of the rows agree on.
			worst = maxf(worst, maxf(steps[steps.size() / 4], -steps[steps.size() * 3 / 4]))
		expect(worst < .04, "no upright edge in the sky at %.1f, %.3f" % [turn, worst])


func run():
	root.unfocusable = true
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	for i in 20:
		await process_frame
	while g.get("loading") and g.loading:
		await process_frame
	g.garage()
	g.weather = 0
	g.launch()
	g.ui.visible = false
	g.set_process(false)
	lens = g.cameras[0]
	await streams()
	await storm()
	g.free()
	print("Seen through: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
