extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

const Controls = preload("res://src/input/RideControls.cs")
const Map = preload("res://src/input/KeyBindings.cs")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func key(code: Key, pressed := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	return e


func pad(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = 2
	e.button_index = button
	e.pressed = true
	return e


func _initialize():
	run.call_deferred()


func run():
	var g = load("res://src/main.tscn").instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	var c: Controls = g.controls
	var b = c.binds
	var file := "user://test-bindings-%d.cfg" % OS.get_process_id()
	b.read(file)
	g.cursor = g.rows().find("Controls")
	g.dispatch_input(key(KEY_ENTER))
	g.dispatch_input(key(KEY_ENTER))
	expect(g.mode == spec.RideGameModeHelp and b.capturing, "open editor from keyboard")
	g.dispatch_input(key(KEY_F11))
	expect(b.capturing and b.mapping[0][0] == KEY_W, "reserve fullscreen")
	g.dispatch_input(key(KEY_Y))
	expect(not b.capturing and b.mapping[0][0] == KEY_Y, "bind throttle")
	b.row = spec.KeyBindingsActions.find("tow")
	g.dispatch_input(key(KEY_ENTER))
	g.dispatch_input(key(KEY_O))
	expect(b.mapping[1][11] == KEY_T, "swap conflict across keyboard halves")
	b.begin(2)
	b.row = spec.KeyBindingsActions.find("cam")
	g.dispatch_input(pad(JOY_BUTTON_A))
	g.dispatch_input(pad(JOY_BUTTON_Y))
	expect(c.ride_event(pad(JOY_BUTTON_Y), true) == [2, "cam"], "reassigned pad camera command")
	expect(c.ride_event(pad(JOY_BUTTON_X), true) == [2, "reset"], "pad conflict swaps buttons")
	b.row = 0
	b.navigate("ok")
	expect(not b.capturing, "axis assignments stay analog")
	var saved := Map.new()
	saved.read(file)
	expect(saved.mapping == b.mapping, "physical keys and pad survive restart")
	g.dispatch_input(key(KEY_ESCAPE))
	expect(g.mode == spec.RideGameModeGarage, "fixed back command still works")
	g.launch()
	c.slots[0] = 2
	g.dispatch_input(key(KEY_W))
	expect(c.slots[0] == 2, "old key no longer takes over")
	g.dispatch_input(key(KEY_Y))
	expect(c.slots[0] == spec.RideControlsLeft, "keyboard takes over from pad")
	Input.parse_input_event(key(KEY_Y))
	Input.parse_input_event(key(KEY_4))
	Input.flush_buffered_events()
	var pressed = c.poll(0)
	expect(pressed[0] == 1. and pressed[6].x == 1., "mapped physical throttle and camera held together")
	Input.parse_input_event(key(KEY_4, false))
	Input.parse_input_event(key(KEY_SHIFT))
	Input.parse_input_event(key(KEY_D))
	Input.flush_buffered_events()
	pressed = g.prefs.control(c.poll(0),g.riders[0])
	expect(pressed[0] == 1. and pressed[1] == 0. and pressed[2] == 1. and pressed[5],
		"remapped throttle, full steering and drift work together without service brake")
	Input.parse_input_event(key(KEY_D, false))
	Input.parse_input_event(key(KEY_SHIFT, false))
	Input.parse_input_event(key(KEY_Y, false))
	Input.flush_buffered_events()
	expect(c.poll(0)[0] == 0., "release throttle")
	g.dispatch_input(key(KEY_UP))
	expect(c.slots[0] == spec.RideControlsRight, "second keyboard layout works solo")
	expect(c.ride_event(key(KEY_O), false) == [spec.RideControlsLeft, "tow"], "tow follows binding")
	expect(c.hint(spec.RideControlsRight, "reset") == "T", "recovery prompt follows swap")
	c.slots = [spec.RideControlsLeft, spec.RideControlsRight]
	c.ride_event(pad(JOY_BUTTON_Y), false)
	expect(c.slots == [spec.RideControlsLeft, spec.RideControlsRight], "no takeover across split view")
	# The live toggle shares the HUD control. Neither route can capture
	# another device's release or override the custom layout.
	var hud_key: int = b.mapping[0][spec.KeyBindingsActions.find("hud")]
	g.dispatch_input(key(hud_key))
	g.hold_hud(.15)
	g.dispatch_input(key(hud_key,false))
	expect(not g.hud and not g.worms,"tap toggles only HUD")
	g.dispatch_input(key(hud_key))
	g.hold_hud(.88)
	g.dispatch_input(key(hud_key,false))
	expect(g.worms and not g.hud and g.hunt.hunters.size() == 1,"hold switches hunts while riding")
	var hud_button: int = b.mapping[2][spec.KeyBindingsActions.find("hud")]
	g.dispatch_input(pad(hud_button))
	g.hold_hud(.52)
	g.dispatch_input(key(hud_key,false))
	g.hold_hud(.4)
	var release := pad(hud_button)
	release.pressed = false
	g.dispatch_input(release)
	expect(not g.worms and not g.hud,"controller hold survives unrelated release")
	g.dispatch_input(pad(hud_button))
	g.pause_ride()
	g.resume()
	g.hold_hud(1.)
	expect(not g.worms and not g.hud,"pause cancels a pending hold")
	g.garage()
	g.menu_pad = 2
	g.mode = spec.RideGameModeFriend
	g.lobby.state = "entry"
	g.lobby.addresses = ["Internet"]
	g.dispatch_input(key(KEY_KP_8))
	var digit := key(KEY_5)
	digit.unicode = 53
	g.dispatch_input(digit)
	expect(g.lobby._draft.begins_with("85"), "keypad and number row in gamepad lobby")
	b.row = spec.KeyBindingsActions.size()
	b.navigate("ok")
	saved.read(file)
	expect(saved.mapping == spec.KeyBindingsDefaults, "restore every layout and save")
	var cfg := ConfigFile.new()
	cfg.set_value("keyboard1", "gas", KEY_ESCAPE)
	cfg.save(file)
	saved.read(file)
	expect(saved.mapping == spec.KeyBindingsDefaults, "invalid settings cannot unbind pause")
	expect(FileAccess.file_exists(file + ".bak"), "previous control layout kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file + ".bak"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	g.free()
	print("Bindings: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
