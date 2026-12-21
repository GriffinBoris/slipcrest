extends SceneTree

const Game = preload("res://src/main.tscn")
const Link = preload("res://src/friend_link.gd")
const Relay = preload("res://src/relay_link.gd")
const Update = preload("res://src/updates.gd")
var checks := 0
var failures := 0
var dir := ""
var g
var u: Update


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _initialize():
	run.call_deferred()


func state(phase: String):
	var data := {"phase": phase, "version":"1.2.3", "notes":["A ride together"], "bytes":100}
	var f := FileAccess.open(dir.path_join("state.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	u.poll(.5, true)


func command() -> String:
	var file := dir.path_join("command")
	if not FileAccess.file_exists(file):
		return ""
	var value := FileAccess.get_file_as_string(file)
	DirAccess.remove_absolute(file)
	return value


func button(code: JoyButton):
	var e := InputEventJoypadButton.new()
	e.device = 2
	e.button_index = code
	e.pressed = true
	g.dispatch_input(e)


func run():
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	u = g.updates
	expect(not "Updates" in g.rows(), "no updater in an unmanaged build")
	dir = OS.get_cache_dir().path_join("slipcrest-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(dir)
	u.folder = dir
	expect("Updates" in g.rows() and u.current == Link.new().release and u.current != "", "managed version")
	state("checking")
	expect(not u.opened, "no blocking startup check")
	state("available")
	expect(u.opened and u.latest == "1.2.3" and u.notes.size() == 1, "startup notes")
	button(JOY_BUTTON_A)
	expect(command() == "", "no accidental acceptance when the prompt opens")
	button(JOY_BUTTON_B)
	expect(not u.opened and g.mode == g.Mode.GARAGE, "defer from controller")
	button(JOY_BUTTON_DPAD_UP)
	button(JOY_BUTTON_DPAD_UP)
	expect(g.rows()[g.cursor] == "Updates", "two presses up from Ride")
	u.poll(.5, true)
	button(JOY_BUTTON_A)
	button(JOY_BUTTON_A)
	expect(command() == "download" and u.phase == "preparing", "confirm download")
	var part := FileAccess.open(dir.path_join("archive"), FileAccess.WRITE)
	part.store_string("x".repeat(38))
	part.close()
	state("downloading")
	expect(is_equal_approx(u.progress, .38), "byte progress")
	button(JOY_BUTTON_A)
	expect(command() == "" and not g.closing, "ignore A during download")
	button(JOY_BUTTON_B)
	expect(command() == "cancel" and not u.opened, "cancel from gamepad")
	state("available")
	expect(not u.opened, "declined update stays in the menu")
	button(JOY_BUTTON_A)
	state("verifying")
	button(JOY_BUTTON_A)
	expect(not g.closing and command() == "", "verification must finish before restart")
	state("ready")
	button(JOY_BUTTON_B)
	expect(not g.closing and command() == "" and not u.opened, "defer staged update")
	button(JOY_BUTTON_A)
	expect(u.press("ok") and u.opened, "restart requires separate confirmation")
	for problem in ["offline", "failed", "space", "rollback"]:
		state(problem)
		u.poll(.5, true)
		button(JOY_BUTTON_A)
		expect(command() == "check" and u.phase == "checking", "retry from " + problem)
	state("current")
	button(JOY_BUTTON_B)
	expect(not u.opened and "v" + u.current == g.value("Updates"), "show current version")
	state("updated")
	u.poll(.5, true)
	button(JOY_BUTTON_A)
	expect(not u.opened and not g.closing, "continue after restart")
	u.startup = true
	g.cursor = 0
	button(JOY_BUTTON_DPAD_DOWN)
	state("available")
	expect(not u.opened and g.cursor == 1, "late network reply does not steal input")
	var link := Relay.new()
	link.phase = "riding"
	var header := PackedByteArray([83, 67, Link.VERSION, Link.BUILD])
	link._binary(header + "go here!".to_ascii_buffer())
	expect(link.peer_release.is_empty(), "only version numbers are accepted")
	link._binary(header + "1.2.3".to_ascii_buffer())
	expect(link.peer_release == "1.2.3", "receive peer version through relay")
	g.session.link = link
	g.session.playing = true
	link.phase = "riding"
	link.last_heard = Time.get_ticks_msec()
	g.session.next_send = Time.get_ticks_msec() + 1000
	g.session.remote = g.riders[0]
	var original = g.sand
	g.sand = g.session.RideSand.new(0)
	g.session.tick(g)
	expect("1.2.3" in g.status and "Update both" in g.status, "visible mismatch warning")
	g.sand = original
	g.session.playing = false
	g.free()
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
	print("Updates: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
