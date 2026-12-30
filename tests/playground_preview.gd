extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Menu and controller rehearsal at 30 fps. No teleports or physics overrides.
const DT := 1. / 120.
var game
var frame := 0
var race_won := false
var prior_pose := Transform3D.IDENTITY
var prior_other := Transform3D.IDENTITY
var restored := false
var distance := 0.
var jump := 0.


func _initialize():
	setup.call_deferred()


func setup():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.selection = [4, 5]
	game.layout = 1
	game.showcase()
	process_frame.connect(step)


func select_item(label: String, cmd := "ok"):
	game.cursor = game.rows().find(label)
	assert(game.cursor >= 0)
	game.press(-2, cmd)


func snap(label: String):
	await RenderingServer.frame_post_draw
	game.get_viewport().get_texture().get_image().save_png("res://build/060/" + label + ".png")


func step():
	frame += 1
	match frame:
		4:
			snap("pair")
		14:
			select_item("Workshop")
		24:
			snap("utv")
		33:
			select_item("Paint", "right")
			select_item("Wheels", "left")
			select_item("Power", "left")
		49:
			select_item("Rider", "right")
		55:
			select_item("Power", "left")
		67:
			snap("truck")
		78:
			select_item("Done")
			game.activity = spec.RideEventsSprint
			game.cursor = game.rows().find("Activity")
		88:
			snap("start")
		95:
			select_item("Ride")
		108:
			game.press(-3, "ok")
		136:
			snap("countdown")
		250:
			snap("hill")
		326:
			snap("side")
		408:
			snap("near")
		476:
			race_won = (
				game.event.ended
				and game.event.run[0].finished > 0.
				and game.event.run[1].finished > 0.
			)
			snap("winner")
		494:
			game.pause_ride()
			prior_pose = game.rigs[0].transform
			prior_other = game.rigs[1].transform
			select_item("Replay / Photo")
			game.replay.cursor = 3.24
			game.press(-2, "cam")
		510:
			snap("replay")
			game.press(-2, "ok")
			game.press(-2, "hud")
		522:
			snap("photo")
		531:
			game.press(-2, "back")
			restored = (
				game.rigs[0].transform == prior_pose
				and game.rigs[1].transform == prior_other
				and game.panels[1].visible
			)
			game.garage()
			game.layout = 0
			game.site = spec.RideGameParkStart + 2
			game.selection[0] = 0
			game.activity = spec.RideEventsStyle
			game.weather = 1
			select_item("Ride")
		708:
			snap("sunset")
		755:
			snap("flight")
		819:
			snap("landing")
		890:
			jump = game.riders[0].best_air
			distance = game.riders[0].total
			game.garage()
			game.weather = 2
			game.activity = spec.RideEventsFree
			game.site = spec.RideGameParkStart + 4
			game.selection = [5, 4]
			game.layout = 2
			select_item("Ride")
			game.press(-3, "ok")
			game.press(-2, "cam")
			game.press(-2, "cam")
		922:
			snap("night")
		990:
			snap("run")
		1010:
			game.pause_ride()
			select_item("Weather", "right")
			game.resume()
		1030:
			snap("wind")
		1065:
			process_frame.disconnect(step)
			print(
				"Playground preview: sprint ",
				race_won,
				" replay restored ",
				restored,
				" jump ",
				jump,
				" distance ",
				distance
			)
			var good := race_won and restored and jump > 1. and distance > 120.
			game.free()
			await create_timer(.36).timeout
			quit(0 if good else 1)
			return
	if game.mode == spec.RideGameModeRide:
		var orbit := Vector2.ZERO
		if frame >= 663 and frame < 846:
			orbit = (
				Vector2(.45, -.23)
				* smoothstep(663., 738., frame)
				* (1. - smoothstep(760., 846., frame))
			)
		var input := [1., 0., 0., 0., 0., false, orbit, false]
		for n in (8 if frame < 476 else 4):
			game.advance(DT, [input, input])
