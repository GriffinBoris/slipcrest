extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Two uncut pulls with different drivers. Rehearse the production controller
# actions. Only advance the game with inputs, never move a vehicle by script.
const Game = preload("res://src/main.tscn")
const DT := 1. / 120.
const IDLE = [0., 0., 0., 0., 0., false]
const GO = [1., 0., 0., 0., 0., false]
var frame := 0
var game
var highest := 0.
var peak := 0.
var freed := false
var joined := false
var wins := 0


func _initialize():
	setup.call_deferred()


func setup():
	game = Game.instantiate()
	game.demo = true
	root.add_child(game)
	game.cursor = game.rows().find("Tow rescue")
	game.showcase()
	process_frame.connect(frame_step)


func choose(label: String):
	game.cursor = game.rows().find(label)
	assert(game.cursor >= 0)
	game.press(-2, "ok")


func frame_step():
	frame += 1
	match frame:
		34:
			game.press(-2, "ok")
		62:
			game.press(-3, "ok")
		102, 327:
			game.press(-3 if frame == 102 else -2, "tow")
			if not game.tow.attached:
				push_error("Failed to connect the strap")
		232, 460:
			game.press(-2, "tow")
		259:
			game.press(-2, "pause")
			choose("Split")
			game.cursor = game.rows().find("Swap roles")
		285:
			game.press(-2, "ok")
		485:
			process_frame.disconnect(frame_step)
			var passed := wins == 2 and joined and freed and peak > .08
			print(
				(
					"Rescue preview: %d wins, peak load %.1f%%, %.1f ft past the start"
					% [wins, 100. * peak, highest / .3048]
				)
			)
			game.free()
			await create_timer(.28).timeout
			quit(0 if passed else 1)
			return
	if game.mode != spec.RideGameModeRide:
		return
	var inputs := [IDLE, IDLE]
	var pilot: int = game.rescue.driver
	if (frame >= 117 and frame <= 228) or (frame >= 342 and frame <= 458):
		inputs[pilot] = GO
	if frame > 224 and frame < 259 or frame >= 450:
		inputs[1 - pilot] = GO
	for tick in 4:
		var was_done: bool = game.rescue.finished
		game.advance(DT, inputs)
		if not was_done and game.rescue.finished:
			wins += 1
			print("  Driver P", pilot + 1, " crossed at ", game.rescue.elapsed)
		if game.tow.attached:
			peak = maxf(peak, game.tow.tension)
			var trailer = game.riders[1 - pilot]
			highest = maxf(highest, trailer.p.z - game.rescue.origin.y)
			joined = joined or trailer.bogged
			freed = freed or not trailer.bogged
