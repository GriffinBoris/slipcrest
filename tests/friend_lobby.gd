extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var FriendLinkApi = load("res://src/network/FriendLink.cs")
const Lobby = preload("res://src/ui/FriendLobby.cs")
const Controls = preload("res://src/input/RideControls.cs")
const SAMPLE := "0167772161000010" # 10.0.0.1 and a PIN with leading zeros.
var checks := 0
var failures := 0


# Keep the production fonts and placement math, recording the draw calls
# instead of opening a graphics device or binding a network socket.
class Paper:
	extends "res://src/ui/ui.gd"
	var labels: Array[String] = []
	var numbers := ""
	var columns := 0
	var clipped := false
	var size: Vector2

	func txt(p: Vector2, s: String, px: int, _c := PAPER, f: Font = body, align := 0, _out := 0):
		labels.append(s)
		if s.length() == 1 and s.is_valid_int():
			numbers += s
		var width := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var left := p.x - align * width * .5
		if left < 0. or left + width > size.x or p.y < px or p.y > size.y:
			clipped = true

	func box(_x: float, _y: float, _w: float, h: float, _c: Color):
		if h == 87.:
			columns += 1

	func keycap(r: Rect2, _cap: String, _pad: bool, _px: int):
		if not Rect2(Vector2.ZERO, size).encloses(r):
			clipped = true

	func slash(_x: float, _y: float, _w: float, _h: float, _c: Color, _cut := 11.):
		pass

	func gradient(
		_x: float, _y: float, _w: float, _h: float, _a: Color, _b: Color, _horizontal := true
	):
		pass


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	network()
	online()
	keyboard()
	controller()
	consent()
	for size: Vector2 in [Vector2(1600, 900), Vector2(2100, 900), Vector2(1600, 1200)]:
		layout(size)
	print("Friend lobby: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func network():
	var l := Lobby.new()
	expect(l.state == "choose" and l.press("back") == "cancel", "leave the menu")
	expect(l.press("ok") == "" and l.message != "", "no attempt without an address")
	l.press("right")
	expect(l.address_index == 0, "empty list cannot wrap")
	l.addresses = ["100.80.12.9", "192.168.55.6"]
	l.press("left")
	expect(l.address_index == 1 and l.message == "", "cycle to LAN")
	l.press("right")
	expect(l.address_index == 0, "cycle back to Tailscale")
	expect(l.press("ok") == "host", "create a ride")
	l.press("down")
	l.press("right")
	expect(l.address_index == 0, "join row leaves host interface alone")
	l.press("up")
	l.address_index = 1
	l.addresses.remove_at(1)
	expect(l.press("ok") == "host" and l.address_index == 0, "survive a missing interface")


func keyboard():
	var l := Lobby.new()
	l.press("down")
	expect(l.press("ok") == "" and l.state == "entry", "begin entry without a listener")
	l.digit(-1)
	l.digit(10)
	expect(l.cursor == 0, "reject non-digits")
	for n in SAMPLE.left(15):
		l.digit(int(n))
	expect(l.press("ok") == "" and l.code == "" and l.message != "", "no silent padding")
	l.digit(0)
	expect(l.message == "" and l.press("ok") == "join", "submit the complete code")
	expect(l.code == SAMPLE and FriendLinkApi.unpack(l.code) == "10.0.0.1", "keep leading zeros")
	l.state = "entry"
	l.message = "Check all four groups of digits."
	l.press("left")
	l.digit(3)
	expect(l.press("ok") == "join" and l.code == SAMPLE.left(14) + "30", "correct a retry")
	expect(l.press("back") == "" and l.state == "choose", "B returns to choices")
	expect(l.press("pause") == "cancel", "Esc returns to garage")


func controller():
	var l := Lobby.new()
	var pad := Controls.new()
	var button := InputEventJoypadButton.new()
	button.pressed = true
	for key in [JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_A]:
		button.button_index = key
		l.press(pad.event(button)[1])
	expect(l.state == "entry", "D-pad opens join")
	l.press("left")
	expect(l.cursor == 15, "left wraps across the four groups")
	l.press("right")
	expect(l.cursor == 0, "right wraps back")
	l.press("down")
	l.press("up")
	for i in SAMPLE.length():
		var n := int(SAMPLE[i])
		for j in mini(n, 10 - n):
			button.button_index = JOY_BUTTON_DPAD_UP if n <= 5 else JOY_BUTTON_DPAD_DOWN
			l.press(pad.event(button)[1])
		if i < 15:
			button.button_index = JOY_BUTTON_DPAD_RIGHT
			l.press(pad.event(button)[1])
	button.button_index = JOY_BUTTON_A
	expect(l.press(pad.event(button)[1]) == "join" and l.code == SAMPLE, "pad enters all digits")
	button.button_index = JOY_BUTTON_B
	expect(l.press(pad.event(button)[1]) == "" and l.state == "choose", "B leaves entry")
	l.press("ok")
	expect(l.code == "" and l.press("ok") == "", "a fresh entry cannot reuse a stale PIN")


func consent():
	var l := Lobby.new()
	l.code = SAMPLE
	for phase in ["connecting", "hosting", "starting"]:
		l.state = phase
		l.digit(8)
		l.press("up")
		expect(l.code == SAMPLE and l.press("ok") == "", phase + " ignores extra confirmation")
		expect(l.press("back") == "stop" and l.press("pause") == "stop", phase + " cancels")
	l.state = "approve"
	expect(l.press("right") == "" and l.press("ok") == "accept", "explicit host approval")
	expect(l.press("back") == "decline" and l.press("pause") == "decline", "decline request")


func layout(size: Vector2):
	var l := Lobby.new()
	l.addresses = ["100.123.201.123", "192.168.223.222"]
	l.code = SAMPLE
	for phase in ["choose", "entry", "hosting", "connecting", "starting", "approve"]:
		var paper := Paper.new()
		paper._ready()
		paper.size = size
		paper.game = {"RIDES": ["Trophy Truck"], "selection": [0]}
		l.state = phase
		l.message = "100.123.201.123" if phase == "approve" else ""
		if phase == "entry":
			for n in SAMPLE:
				l.digit(int(n))
		l.draw(paper, size)
		expect(not paper.clipped and paper.labels.size() > 6, phase + " fits " + str(size))
		if phase in ["entry", "hosting", "connecting", "starting"]:
			expect(paper.numbers == SAMPLE and paper.columns == 4, phase + " shows four groups")
		elif phase == "approve":
			expect(l.message in paper.labels and paper.numbers == "", "address replaces PIN")
		paper.free()


func online():
	var l := Lobby.new()
	l.addresses = [spec.FriendLobbyInternet, "192.168.1.1"]
	expect(l.online() and l.press("ok") == "host", "default internet")
	l.press("down")
	l.press("right")
	expect(not l.online() and l.length() == 16, "LAN guest")
	l.press("left")
	l.press("ok")
	for n in "009":
		l.digit(int(n))
	expect(l.press("ok") == "", "reject short invite")
	l.digit(2)
	expect(l.press("ok") == "join" and l.code == "0092", "four digits keep leading zeros")
	for state in ["choose", "opening", "entry", "hosting", "connecting", "starting", "approve", "syncing"]:
		var paper := Paper.new()
		paper._ready()
		paper.size = Vector2(1600, 900)
		paper.game = {"RIDES": ["Sand Rail 1600"], "selection": [0]}
		l.state = state
		l.message = "0041" if state in ["starting", "approve"] else ""
		l.draw(paper, paper.size)
		expect(not paper.clipped, state + " internet fits")
		if state == "choose":
			expect("DROP ZONE" in paper.labels and "CREATE RIDE" in paper.labels, "host sees their start before creating a room")
		if state in ["starting", "approve"]:
			expect("0041" in paper.labels and "MATCH NUMBER" in paper.labels, "pairing number with leading zeros")
		if state == "entry" or state == "hosting":
			expect(paper.columns == 1 and paper.numbers == l.code, "one four digit code")
		if state in ["opening", "syncing"]:
			expect(l.press("back") == "stop", "cancel pending relay handshake")
		paper.free()
