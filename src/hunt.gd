extends RefCounted
const Worm = preload("res://src/sandworm.gd")
const View = preload("res://src/worm_view.gd")
const SOUNDS = [
	preload("res://assets/audio/tremor.wav"), preload("res://assets/audio/breach.wav"),
	preload("res://assets/audio/collapse.wav")
]
const TIMES := [Worm.TRACK, -.19, Worm.BITE - .08]
var hunters: Array[Worm] = []
var visuals := []
var voices := []
var last := []


func clear():
	for view in visuals:
		view.free()
	visuals.clear()
	for bank in voices:
		for s in bank:
			s.stop()
			s.queue_free()
	voices.clear()
	hunters.clear()
	last.clear()


func begin(g):
	clear()
	if not g.worms or not g.event_can_hunt():
		return
	for i in g.active:
		var w := Worm.new()
		w.reset(2. + i * 7.)
		w.side = 1. if not i else -1.
		hunters.append(w)
		last.append(-100.)
		var bank := []
		if g.views:
			for source in SOUNDS:
				var s := AudioStreamPlayer.new()
				s.stream = source
				if g.active == 2:
					s.bus = ["Main left","Main right"][i]
				g.add_child(s)
				bank.append(s)
		voices.append(bank)


func freeze(on: bool):
	for bank in voices:
		for s in bank:
			s.stream_paused = on


func reset(i: int):
	if i < hunters.size():
		hunters[i].reset(5.)
		last[i] = -100.
		for s in voices[i]:
			s.stop()


func step(g, dt: float):
	if g.mode != g.Mode.RIDE:
		return
	for i in hunters.size():
		if hunters[i].tick(g.riders[i],dt):
			if is_instance_of(g.session, g.GroupRide):
				g.session.unhook(g)
			else:
				g.tow.release()
			g.notify_user("Caught by a sandworm")
			g._rumble(i,g.riders[i],0.,dt)


func snapshot() -> Array:
	var poses := []
	for w in hunters:
		poses.append(w.snapshot())
	return poses


func show(g, poses: Array):
	if not g.views:
		return
	for i in poses.size():
		if poses[i] and i >= visuals.size():
			while visuals.size() <= i:
				var view := View.new()
				g.desert.add_child(view)
				visuals.append(view)
	for i in visuals.size():
		visuals[i].display(poses[i] if i < poses.size() else [],g.sand)


func render(g):
	var poses := snapshot()
	for i in g.active:
		var framing := 0.
		if i < hunters.size():
			var w := hunters[i]
			var t := w.age
			if t >= Worm.TRACK:
				var span := w.strike.distance_to(g.riders[i].p)
				framing = smoothstep(-1.08,.12,t) * (1. - smoothstep(1.8,3.75,t))
				framing *= 1. - smoothstep(35.,100.,span)
			for k in voices[i].size():
				var s: AudioStreamPlayer = voices[i][k]
				if not g.audio_on or t < Worm.TRACK:
					s.stop()
				elif last[i] < TIMES[k] and t >= TIMES[k] and t - TIMES[k] < .65:
					s.pitch_scale = clampf(1. / w.scale,.9,1.08)
					s.volume_linear = [.39,.65,.61][k]
					s.play()
			last[i] = t
		g.cameras[i].breach = framing
	if hunters and is_instance_of(g.session, g.GroupRide):
		g.session.append_worms(g,poses)
	show(g,poses)


func warning(ui, i: int, width: float):
	if i >= hunters.size():
		return
	var w := hunters[i]
	if w.age < Worm.TRACK or w.age > Worm.BITE or w.caught:
		return
	var locked := w.age >= Worm.LOCK
	var hue: Color = ui.ORANGE if locked else ui.YELLOW
	var x := minf(180.,width*.5)
	var m = ui.game.riders[i]
	var blocked: bool = m.bogged or m.disabled > 0. or ui.game.tow.attached
	var y := 206. if blocked and width < 1130. else 110.
	ui.box(x - 147.,y - 26.,294.,44.,Color("10161dd9"))
	ui.txt(Vector2(x,y+4.),"SANDWORM   /   DODGE!" if locked else "SANDWORM   /   TRACKING",23,hue,ui.DISPLAY,1)
	ui.box(x-147.,y+15.,294.*(Worm.BITE-w.age)/(Worm.BITE-Worm.TRACK),4.,hue)
