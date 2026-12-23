extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Normal-speed, controller-equivalent inputs, with fresh sand between takes.
const DT := 1. / 120.
var game
var frame := 0
var takeoff := -1
var rotation := Vector3.ZERO


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.selection[0] = 0
	game.shake = false
	process_frame.connect(advance)


func advance():
	if frame in [0, 114, 246]:
		if frame:
			game.garage()
		game.sand.reseed(0)
		game.site = spec.RideGameParkStart if frame == 246 else 0
		game.launch()
	var m = game.riders[0]
	for i in 4:
		var tick := frame * 4 + i
		var orbit := Vector2.ZERO
		var pitch := 0.
		var brake := 0.
		var pedal := 1.
		if frame < 114:
			brake = 1. if frame < 42 else 0.
			orbit = Vector2(.39, -.23) * (1. - smoothstep(62., 106., frame))
		elif frame < 246:
			orbit = Vector2(.48, -.21)
			if frame >= 129:
				pitch = -1.
		else:
			# Match the Wall Run approach in tests/freeride.gd.
			var crest: float = game.start_at(spec.RideGameParkStart).y + 108.
			if takeoff < 0 and m.p.z >= crest and m.air >= .14:
				takeoff = tick
			if takeoff >= 0:
				var t := (tick - takeoff) * DT
				pitch = -1. if t < 1.58 else 0.
				orbit = (
					Vector2(.37, -.18) * smoothstep(.0, .62, t) * (1. - smoothstep(1.7, 2.64, t))
				)
				if m.flying:
					rotation += m.basis.transposed() * m.spin * DT
		game.advance(DT, [[pedal, brake, 0., pitch, 0., false, orbit, false]])
	if frame % 10 == 0:
		print(
			(
				"frame %d speed %.1f air %.2f pitch %.1f bank %.1f slip %.2f crashes %d"
				% [
					frame,
					m.speed() * .62137,
					m.air,
					rad_to_deg(asin(m.basis.z.y)),
					rad_to_deg(asin(m.basis.x.y)),
					m.wheels.back().slip,
					m.crash_count
				]
			)
		)
	frame += 1
	if frame == 594:
		process_frame.disconnect(advance)
		print(
			"Freeride preview completed. Takeoff ",
			takeoff,
			" rotation ",
			rotation,
			" crashes ",
			m.crash_count
		)
		game.free()
		await create_timer(.16).timeout
		quit()
