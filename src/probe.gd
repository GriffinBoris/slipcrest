extends RefCounted


# Build verification runs inside a shipped binary. Exercise the embedded data
# and both players without loading, modifying or saving player settings.
static func verify(game):
	var tree: SceneTree = game.get_tree()
	var ok: bool = game.sand.data.size() == game.Sand.N * game.Sand.N * 2
	if ok:
		for layout in [0, 1, 2]:
			game.garage()
			game.layout = layout
			if layout:
				game.press(-2, "down")
				game.press(-2, "ok")
				game.press(-2, "down")
				game.press(-2, "down")
			game.press(-2, "ok")
			game.press(-2, "ok")
			if layout:
				game.press(-3, "ok")
			var frames := 0
			var time := Time.get_ticks_usec()
			var throttle := [1., 0., 0., 0., 0., false]
			for tick in 840:
				game.advance(1. / 120., [throttle, throttle])
				if tick % 4 == 0 and not game.views.is_empty():
					await tree.process_frame
					frames += 1
			var f := frames * 1000000. / maxi(1, Time.get_ticks_usec() - time)
			print("Ride ", game.LAYOUTS[layout], " frames ", frames, " rate %.1f" % f)
			for engine in game.motors:
				print("  Mixer streams ", engine.voices.size(), " skips ", engine.skips())
				ok = ok and engine.voices.size() == 7
				for voice in engine.voices:
					# A primed buffer can have joins even if mixing stalled on a layout switch.
					ok = ok and voice.joins > 0 and voice.playback.get_playback_position() > 0.
			for m in game.riders:
				print("  Rider distance %.1f m, best flight %.2f s, last jump %.2f m, crashes %d" % [m.total, m.best_air, m.last_distance, m.crash_count])
				# The first two smaller Launch Valley jumps land within seven seconds.
				ok = ok and m.total > 120. and m.best_air > .85 and m.best_air < 1.2
				ok = ok and m.last_distance > 22. and m.crash_count == 0
			ok = ok and game.active == (2 if layout else 1)
		game.garage()
		game.cursor = game.rows().find("Tow rescue")
		game.press(-2, "ok")
		game.press(-3, "ok")
		var idle := [0., 0., 0., 0., 0., false]
		var pull := [1., 0., 0., 0., 0., false]
		ok = ok and game.training and game.riders[1].bogged
		for tick in 540:
			if tick == 60:
				game.press(-3, "tow")
			game.advance(1. / 120., [pull if tick >= 90 else idle, idle])
			if tick % 4 == 0 and not game.views.is_empty():
				await tree.process_frame
		ok = ok and game.rescue.finished and game.tow.attached and not game.riders[1].bogged
		print("Rescue completed ", game.rescue.finished, " in %.2f s" % game.rescue.elapsed)
		game.garage()
		game.layout = 1
		game.selection = [4, 5]
		game.activity = game.Events.DRAG
		game.weather = 4
		game.cursor = game.rows().find("Ride")
		game.press(-2, "ok")
		game.press(-3, "ok")
		for tick in 964:
			game.advance(1. / 120., [pull, pull])
			if tick % 8 == 0 and not game.views.is_empty():
				await tree.process_frame
		for r in game.event.run:
			ok = ok and r.sixty > 0. and r.sixty < 4.6
			print("Salt Flats 0-60 mph  %.2f s" % r.sixty)
		ok = (
			ok
			and game.event.run.size() == 2
			and game.riders[0].kind == 4
			and game.riders[1].kind == 5
		)
	game.garage()
	print("SLIPCREST READY" if ok else "SLIPCREST CHECK FAILED")
	await tree.create_timer(.25).timeout
	tree.quit(0 if ok else 1)
