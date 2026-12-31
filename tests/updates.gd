extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var RideSandApi = load("res://src/simulation/multiplayer/RideSand.cs")

const Game = preload("res://src/main.tscn")
const Link = preload("res://src/network/FriendLink.cs")
const Relay = preload("res://src/network/RelayLink.cs")
const Update = preload("res://src/storage/GameUpdates.cs")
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


func keyboard(code: Key):
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	g.dispatch_input(e)


func exit_only(problem: String):
	u.poll(.5,true)
	expect(u.locked() and u.opened and u.press("back")=="quit" and u.opened,"exit instead of skip during "+problem)
	button(JOY_BUTTON_START)
	expect(g.mode==spec.RideGameModeGarage and u.opened and not g.closing,"pause does not bypass "+problem)


func standalone():
	var app := Update.new()
	app.web = HTTPRequest.new()
	app.current = "0.9.0"
	var info := {"format":1,"version":"0.10.0","notes":["New release"],"bytes":100}
	var read := func():
		app._received(HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),JSON.stringify(info).to_utf8_buffer())
	read.call()
	expect(app.locked() and app.latest=="0.10.0","numeric standalone version order")
	app._received(HTTPRequest.RESULT_TIMEOUT,0,PackedStringArray(),PackedByteArray())
	expect(app.phase=="offline" and app.locked(),"offline after a known update stays locked")
	for invalid in ["0.10", "v2.0.0", "1.2.3/..", "1.2.-1", "1.02.3", "1.200000.0", "", 22]:
		info.version = invalid
		read.call()
		expect(app.phase=="failed" and app.locked(),"malformed feed "+str(invalid))
	info.version = "0.8.4"
	read.call()
	expect(app.phase=="current" and not app.locked(),"no downgrade on older stable feed")
	app.web.free()


func run():
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	u = g.updates
	expect(not "Updates" in g.rows() and not u.locked(),"editor / verification bypass")
	dir = OS.get_cache_dir().path_join("slipcrest-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(dir)
	u.folder = dir
	var record := dir.path_join("required-version")
	u.begin(record)
	var retry := Update.new()
	retry.folder = dir
	retry.begin(record)
	DirAccess.make_dir_absolute(record + ".part")
	var available := {"phase":"available", "version":"1.2.3"}
	retry.apply_status(available)
	expect(retry.locked() and retry.error != "" and not FileAccess.file_exists(record), "failed write keeps update required")
	DirAccess.remove_absolute(record + ".part")
	retry.apply_status(available)
	var offline := Update.new()
	offline.folder = dir
	offline.begin(record)
	offline.apply_status({"phase":"offline"})
	expect(offline.locked(), "same release retries after failed write and survives offline restart")
	offline.apply_status({"phase":"current"})
	DirAccess.make_dir_absolute(record + ".part")
	offline.apply_status(available)
	DirAccess.remove_absolute(record + ".part")
	offline.poll(4., true)
	expect(offline.error == "" and FileAccess.file_exists(record), "retry even if the launcher status stays unchanged")
	offline.apply_status({"phase":"current"})
	expect("Updates" in g.rows() and u.current == Link.new().release and u.current != "", "managed version")
	button(JOY_BUTTON_A)
	keyboard(KEY_ENTER)
	expect(g.mode==spec.RideGameModeGarage and u.opened and not g.closing,"no start before first check")
	state("checking")
	exit_only("checking")
	button(JOY_BUTTON_DPAD_DOWN)
	keyboard(KEY_ENTER)
	expect(g.cursor==0 and g.mode==spec.RideGameModeGarage,"cannot race the check")
	state("available")
	expect(u.opened and u.latest=="1.2.3" and u.notes.size()==1,"required release notes")
	button(JOY_BUTTON_A)
	expect(command()=="","no accidental acceptance")
	exit_only("available")
	expect(FileAccess.get_file_as_string(record)=="1.2.3","remember required build")
	keyboard(KEY_ENTER)
	expect(command()=="download" and u.phase=="preparing","confirm download")
	state("preparing")
	exit_only("preparing")
	var part := FileAccess.open(dir.path_join("archive"),FileAccess.WRITE)
	part.store_string("x".repeat(38))
	part.close()
	state("downloading")
	expect(is_equal_approx(u.progress,.38),"byte progress")
	exit_only("downloading")
	button(JOY_BUTTON_A)
	expect(command()=="" and not g.closing,"no cancel or restart during download")
	state("verifying")
	exit_only("verifying")
	button(JOY_BUTTON_A)
	expect(not g.closing and command()=="","verification must finish before restart")
	state("ready")
	exit_only("ready")
	expect(u.press("ok")=="restart" and u.opened,"restart requires confirmation")
	for problem in ["offline","failed","space","rollback"]:
		state(problem)
		exit_only(problem)
		button(JOY_BUTTON_A)
		expect(command()=="check" and u.phase=="checking" and u.locked(),"retry from "+problem)
	state("checking")
	u.poll(26.,true)
	expect(u.phase=="failed" and u.locked(),"unresponsive launcher offers retry")
	var next := Update.new()
	next.folder = dir
	next.begin(record)
	next.apply_status({"phase":"offline"})
	expect(next.locked() and next.required=="1.2.3","offline relaunch cannot bypass confirmed update")
	next.current = "1.2.3"
	next.begin(record)
	next.apply_status({"phase":"updated"})
	expect(not next.locked() and not FileAccess.file_exists(record),"successful install clears record")
	state("updated")
	u.poll(.5,true)
	button(JOY_BUTTON_A)
	expect(not u.opened and not g.closing and not u.locked(),"continue after restart")
	u.check(true)
	expect(command()=="check","start fresh check")
	state("current")
	expect(not u.opened and not u.locked() and "v"+u.current==g.value("Updates"),"current goes directly to garage")
	button(JOY_BUTTON_DPAD_UP)
	button(JOY_BUTTON_DPAD_UP)
	expect(g.rows()[g.cursor]=="Updates","two presses up from Ride")
	button(JOY_BUTTON_A)
	expect(u.opened,"manual check screen")
	keyboard(KEY_ESCAPE)
	expect(not u.opened and not g.closing,"escape returns when current")
	u.checked_at = Time.get_ticks_msec()-spec.GameUpdatesRecheckMs
	u.poll(.5,true)
	expect(command()=="check" and u.locked(),"stale garage rechecks")
	state("offline")
	u.poll(.5,true)
	button(JOY_BUTTON_B)
	expect(not u.opened and not u.locked() and u.online_check_due(),"offline local play only when no known update")
	g.cursor = g.rows().find("Ride with friend")
	button(JOY_BUTTON_A)
	button(JOY_BUTTON_A)
	expect(g.mode==spec.RideGameModeGarage and u.locked() and command()=="check","no internet ride without successful check")
	state("offline")
	u.poll(.5,true)
	button(JOY_BUTTON_B)
	g.cursor = 0
	button(JOY_BUTTON_A)
	button(JOY_BUTTON_A)
	expect(g.mode==spec.RideGameModeRide,"offline ride works")
	g.garage()
	state("current")
	u.poll(.5,true)
	state("available")
	expect(u.locked() and u.opened,"late notice always opens the gate")
	standalone()
	for field in [0,4,6]:
		var link := Relay.new()
		link.phase = "syncing"
		link.hosting = true
		var header := PackedByteArray([83,67,spec.FriendLinkVersion,spec.FriendLinkHello])
		var kit := PackedByteArray()
		kit.resize(10)
		var versions: PackedByteArray = link.revisions()
		versions[field] ^= 1
		link._binary(header + kit + versions)
		expect(link.phase.is_empty() and link.theirs.is_empty() and "Update both" in link.reason,
			"reject incompatible game, map or physics before entry")
	g.free()
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
	print("Updates: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
