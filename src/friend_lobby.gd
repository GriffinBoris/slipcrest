extends RefCounted

# The game owns the connection. Only a confirmed action crosses this boundary.
const Link = preload("res://src/friend_link.gd")
const INTERNET := "Internet"
const WIDTH := 726.
var addresses: Array = []
var address_index := 0
var code := ""
var state := "choose"
var message := ""
var choice := 0
var cursor := 0
var _draft := " ".repeat(16)
var _pad := false


func online() -> bool:
	return not addresses.is_empty() and addresses[posmod(address_index, addresses.size())] == INTERNET


func length() -> int:
	return 8 if online() else 16


func digit(n: int) -> void:
	if state != "entry" or n < 0 or n > 9:
		return
	_draft[cursor] = str(n)
	cursor = mini(length() - 1, cursor + 1)
	_pad = false
	message = ""


func press(cmd: String) -> String:
	var back := cmd == "back" or cmd == "pause"
	match state:
		"choose":
			if back:
				return "cancel"
			if cmd in ["up", "down"]:
				choice = 1 - choice
				message = ""
			elif cmd in ["left", "right"] and (choice == 0 or INTERNET in addresses) and addresses.size() > 1:
				var delta := 1 if cmd == "right" else -1
				address_index = posmod(address_index + delta, addresses.size())
				message = ""
			elif cmd == "ok":
				message = ""
				if choice == 0:
					if addresses.is_empty():
						message = "Connect to Wi-Fi or Tailscale, then reopen this menu."
						return ""
					address_index = posmod(address_index, addresses.size())
					return "host"
				state = "entry"
				cursor = 0
				code = ""
				_draft = " ".repeat(length())
				_pad = false
		"entry":
			if back:
				state = "choose"
				choice = 1
				message = ""
			elif cmd in ["left", "right"]:
				# Moving past a zero on the pad commits it without requiring
				# a separate button for each digit of the address and PIN.
				if _draft[cursor] == " ":
					_draft[cursor] = "0"
				cursor = posmod(cursor + (1 if cmd == "right" else -1), length())
				_pad = true
				message = ""
			elif cmd in ["up", "down"]:
				var n := int(_draft[cursor]) if _draft[cursor] != " " else 0
				_draft[cursor] = str(posmod(n + (1 if cmd == "up" else -1), 10))
				_pad = true
				message = ""
			elif cmd == "ok":
				if _pad and _draft[cursor] == " ":
					_draft[cursor] = "0"
				var gap := _draft.find(" ")
				if gap >= 0:
					message = "Finish all %d digits to join." % length()
					cursor = gap
					return ""
				code = _draft
				message = ""
				return "join"
		"approve":
			if cmd == "ok":
				return "accept"
			if back:
				return "decline"
		"opening", "hosting", "connecting", "starting", "syncing":
			if back:
				return "stop"
	return ""


func _network() -> String:
	if online():
		return INTERNET
	if addresses.is_empty():
		return "No local address"
	var ip: String = addresses[posmod(address_index, addresses.size())]
	var label := "Tailscale" if Link.scope(ip) == "mesh" else "LAN"
	return label + "   /   " + ip


func _options(ui, x: float, y: float) -> void:
	for row in 2:
		var top := y + 87. * row
		var active := row == choice
		if active:
			ui.slash(x - 18., top, WIDTH + 10., 76., ui.ORANGE, 16.)
			ui.slash(x + WIDTH - 2., top, 27., 76., ui.ORANGE, 16.)
		else:
			ui.box(x, top + 76., WIDTH, 1., Color("ffffff40"))
		var label := "CREATE RIDE" if row == 0 else "JOIN WITH CODE"
		ui.txt(Vector2(x + (21. if active else 6.), top + 51.), label, 38, ui.PAPER, ui.DISPLAY)
		var value := _network() if row == 0 else "%d digits" % length()
		if addresses.size() > 1 and active:
			value = "‹    " + value + "    ›"
		ui.txt(Vector2(x + WIDTH - 37., top + 46.), value, 24, ui.PAPER, ui.body, 2)


func _numbers(ui, x: float, y: float) -> void:
	var entry := state == "entry"
	var digits := _draft if entry else code
	var accent: Color = ui.ORANGE if state == "hosting" else ui.CYAN
	var pitch := 84. if online() else 40.
	var width := pitch * 4. + 2.
	for group in (2 if online() else 4):
		var left := x + group * (width + 26.)
		ui.box(left, y, width, 87., Color("071019c9"))
		ui.box(left, y + 87., width, 3., accent if not entry else Color("ffffff4d"))
		for column in 4:
			var index := 4 * group + column
			var value := digits[index] if index < digits.length() else " "
			var center := left + 1. + (column + .5) * pitch
			var ink: Color = ui.PAPER
			if entry and index == cursor:
				ui.box(center - pitch * .5, y - 3., pitch, 96., ui.CYAN)
				ink = ui.INK
				if value == " ":
					# A partial keyboard entry still needs an explicit zero.
					value = "0" if _pad or _draft.strip_edges().is_empty() else "–"
			elif value == " ":
				value = "–"
				ink = ui.DIM
			ui.txt(Vector2(center, y + 63.), value, 52, ink, ui.body, 1)


func draw(ui, size: Vector2) -> void:
	var x := 90. + (size.x - 1600.) * .12
	var y := (size.y - 900.) * .5
	var edge := x + WIDTH
	ui.gradient(0, 0, edge, size.y, Color("091019fc"), Color("091019df"))
	ui.gradient(edge, 0, 366., size.y, Color("091019df"), Color("09101900"))
	ui.gradient(0, size.y - 238., size.x, 238., Color("060c1300"), Color("060c13eb"), false)
	ui.mark(x, y + 69., 1.08)
	ui.txt(Vector2(x + 89., y + 93.), "SLIPCREST     /     FREE RIDE ONLY", 22)
	var title := "RIDE WITH A FRIEND"
	var line := "Internet   /   Play from different homes with a private code."
	if not online():
		line = "Private network   /   Use the same Wi-Fi or Tailscale."
	var note := ""
	var hint := ""
	match state:
		"choose":
			_options(ui, x, y + 312.)
			if choice == 0:
				note = "Host with your drop zone, weather and dune seed." if online() else "Choose the network you and your friend share."
				if addresses.size() <= 1:
					note = "Host with the drop zone and weather you chose in the garage."
				hint = "↑ ↓   Select      "
				if addresses.size() > 1:
					hint += "‹ ›   Network      "
				hint += "A / Enter   Create      B / Esc   Garage"
			else:
				note = "Ask for the eight-digit invite." if online() else "Ask for the 16-digit network code."
				hint = "↑ ↓   Select      ‹ ›   Network      A / Enter   Enter code      B / Esc   Garage"
		"starting" when online():
			title = "WAITING FOR HOST"
			line = "Read this number to your friend before they accept."
			ui.txt(Vector2(x, y + 332.), "MATCH NUMBER", 27, ui.CYAN, ui.DISPLAY)
			ui.txt(Vector2(x, y + 428.), message, 82)
			note = "If the numbers differ, cancel and ask for a new invite."
			hint = "B / Esc   Cancel"
		"approve":
			title = "RIDER REQUEST"
			line = "Check the address with your friend before accepting."
			if online():
				line = "Check this number with your friend before accepting."
			ui.txt(Vector2(x, y + 332.), "MATCH NUMBER" if online() else "GUEST ADDRESS", 27, ui.CYAN, ui.DISPLAY)
			ui.txt(Vector2(x, y + 406.), message, 52)
			ui.slash(x - 13., y + 445., 338., 74., ui.ORANGE, 16.)
			ui.txt(Vector2(x + 17., y + 494.), "A / ENTER    ACCEPT", 34, ui.PAPER, ui.DISPLAY)
			ui.txt(Vector2(x + 362., y + 494.), "B / ESC    DECLINE", 34, ui.PAPER, ui.DISPLAY)
			hint = "Only accept the rider you invited."
		"opening", "syncing":
			title = "CREATING RIDE" if state == "opening" else "JOINING RIDE"
			line = "Connecting to the ride server." if state == "opening" else "Loading your machines and drop zone."
			hint = "B / Esc   Cancel"
		_:
			var label := "INVITE CODE"
			var detail := ""
			match state:
				"entry":
					title = "JOIN WITH CODE"
					detail = "%02d   /   %02d" % [cursor + 1, length()]
					note = "Type the digits or use the D-pad. Move past a zero to keep it."
					hint = "‹ ›   Move      ↑ ↓   Change digit      A / Enter   Join      B / Esc   Back"
				"hosting":
					title = "INVITE A FRIEND"
					label = "YOUR INVITE CODE"
					detail = _network()
					note = "Share privately. This invite expires in five minutes."
					hint = "B / Esc   Stop hosting"
				"connecting":
					title = "CONNECTING"
					line = "Sending your request to the host."
					hint = "B / Esc   Cancel"
				"starting":
					title = "WAITING FOR HOST"
					line = "Your friend needs to approve the ride on their screen."
					hint = "B / Esc   Cancel"
			ui.txt(Vector2(x, y + 328.), label, 27, ui.PAPER, ui.DISPLAY)
			ui.txt(Vector2(edge, y + 328.), detail, 22, ui.DIM, ui.body, 2)
			_numbers(ui, x, y + 354.)
	ui.txt(Vector2(x - 11., y + 199.), title, 94, ui.PAPER, ui.DISPLAY)
	ui.txt(Vector2(x, y + 250.), line, 26, ui.PAPER)
	if note:
		ui.txt(Vector2(x, y + 534.), note, 23, ui.PAPER)
	if message and state != "approve" and not (state == "starting" and online()):
		ui.txt(Vector2(x, y + 576.), message, 22, ui.YELLOW)
	ui.gradient(x, y + 610., WIDTH, 1., Color("ffffff5a"), Color("ffffff00"))
	ui.slash(x, y + 650., 50., 5., ui.CYAN, 3.)
	ui.txt(Vector2(x + 67., y + 661.), "TWO RIDERS", 26, ui.CYAN, ui.DISPLAY)
	ui.txt(Vector2(x, y + 704.), "Pick your vehicle under Rider 1 in each garage.", 23)
	ui.txt(Vector2(x, y + 742.), "You each control your own camera. Tracks last for this ride.", 23)
	ui.txt(Vector2(x, size.y - 55.), hint, 23, ui.PAPER)
	var game = ui.game
	if game:
		var ride: String = game.RIDES[game.selection[0]]
		ui.txt(Vector2(size.x - 80., size.y - 54.), "RIDER 1    /    " + ride.to_upper(), 35,
			ui.PAPER, ui.DISPLAY, 2, 4)
