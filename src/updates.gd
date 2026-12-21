extends RefCounted
# Only the managed Steam launcher supplies a private session directory.
# The game never executes downloaded code or accepts a URL from a peer.
const RESTART := 42
const PHASES := [
	"checking", "current", "available", "preparing", "downloading", "verifying",
	"ready", "starting", "updated", "rollback", "offline", "failed", "space"
]
const HEADINGS := {
	"checking": "CHECKING FOR UPDATES", "current": "UP TO DATE", "available": "UPDATE AVAILABLE",
	"preparing": "PREPARING DOWNLOAD", "downloading": "DOWNLOADING", "verifying": "TESTING THE BUILD",
	"ready": "READY TO RESTART", "starting": "STARTING UP", "updated": "UPDATE COMPLETE",
	"rollback": "BACK ON YOUR PREVIOUS BUILD", "offline": "COULDN’T REACH GITHUB",
	"failed": "UPDATE INTERRUPTED", "space": "MORE SPACE NEEDED"
}
const MESSAGES := {
	"checking": "Looking for the latest stable release. You can play while we check.",
	"current": "You have the latest release. You’re ready to ride.",
	"available": "Download now, then choose when to restart. Your saves and controls stay here.",
	"preparing": "Checking free space for the new build.",
	"downloading": "Your current build stays available while the update downloads.",
	"verifying": "Checking the download and running a test ride. This may take a minute.",
	"ready": "Restart to finish. Your saved rides, tracks and controls will be kept.",
	"starting": "Waiting for the new garage to open.",
	"updated": "The new garage opened successfully. You’re ready to ride.",
	"rollback": "The new build couldn’t start. You can keep playing this version.",
	"offline": "Check your connection or keep playing offline.",
	"failed": "Your current build is unchanged. Check your connection and try again.",
	"space": "Free some storage on this device, then check again."
}
var folder := ""
var current: String = ProjectSettings.get_setting("application/config/version", "")
var opened := false
var phase := "checking"
var latest := ""
var notes: Array = []
var total := 0
var progress := 0.
var delay := 0.
var startup := true
var sent_boot := false
var guard := 0.
var error := ""
var last := ""


func connect_launcher():
	var path := OS.get_environment("SLIPCREST_UPDATE_DIR")
	if path.is_absolute_path() and DirAccess.dir_exists_absolute(path):
		folder = path


func _write(name: String, value: String) -> bool:
	var target := folder.path_join(name)
	var file := FileAccess.open(target + ".part", FileAccess.WRITE)
	if not file:
		return false
	file.store_string(value)
	file.close()
	return DirAccess.rename_absolute(target + ".part", target) == OK


func _request(cmd: String):
	last = ""
	if not _write("command", cmd):
		error = "Launcher unavailable. Close and reopen Slipcrest."
		phase = "failed"
	elif cmd == "check":
		phase = "checking"
	elif cmd == "download":
		phase = "preparing"
		progress = 0.


func poll(dt: float, garage: bool):
	if folder.is_empty():
		return
	if not sent_boot and Engine.get_frames_drawn() >= 2:
		sent_boot = _write("booted", current)
	guard = maxf(0., guard - dt)
	delay -= dt
	if delay > 0. or FileAccess.file_exists(folder.path_join("command")):
		return
	delay = .12
	var file := FileAccess.open(folder.path_join("state.json"), FileAccess.READ)
	if not file or file.get_length() > 16384:
		return
	var data := file.get_as_text()
	if data != last:
		last = data
		var status = JSON.parse_string(data)
		if typeof(status) != TYPE_DICTIONARY or status.get("phase") not in PHASES:
			phase = "failed"
			return
		phase = status.phase
		latest = status.get("version", "")
		notes = status.get("notes", [])
		total = int(status.get("bytes", 0))
		if phase in ["updated", "rollback"] or (phase == "available" and startup):
			if garage:
				opened = true
				guard = .35
			startup = false
	if phase == "downloading" and total > 0:
		var archive := FileAccess.open(folder.path_join("archive"), FileAccess.READ)
		if archive:
			progress = clampf(float(archive.get_length()) / total, 0., 1.)


func badge() -> String:
	match phase:
		"available":
			return "New   " + latest
		"ready":
			return "Restart"
		"checking":
			return "Checking…"
		"offline":
			return "Offline"
		"failed", "space", "rollback":
			return "Retry"
	return "v" + current


func show():
	opened = true
	startup = false
	error = ""


func press(cmd: String) -> bool:
	if cmd in ["back", "pause"]:
		if phase in ["preparing", "downloading", "verifying"]:
			_request("cancel")
		opened = false
		return false
	if guard > 0. or cmd != "ok":
		return false
	error = ""
	match phase:
		"available":
			_request("download")
		"ready":
			return true
		"updated":
			opened = false
		"current", "failed", "offline", "space", "rollback":
			_request("check")
	return false


func draw(ui, size: Vector2):
	var x := (size.x - 1016.) * .5
	var y := (size.y - 586.) * .5
	var left := x + 62.
	ui.box(0, 0, size.x, size.y, Color("040b13b8"))
	ui.box(x, y, 1016, 586, Color("101a24fa"))
	ui.box(x, y, 1016, 5, ui.ORANGE)
	ui.mark(left, y + 42, .82)
	ui.txt(Vector2(left + 68, y + 61), "SLIPCREST    /    GAME UPDATES", 22, ui.PAPER, ui.DISPLAY)
	ui.txt(Vector2(x + 954, y + 61), "INSTALLED     " + current, 21, ui.DIM, ui.body, 2)
	ui.txt(Vector2(left - 4, y + 146), HEADINGS[phase], 65, ui.PAPER, ui.DISPLAY)
	var pending := phase in ["available", "preparing", "downloading", "verifying", "ready"]
	if pending:
		var line := "VERSION   " + latest + "      /      %d MB" % ceili(total / 1000000.)
		if phase == "downloading":
			line += "      /      %d%%" % floori(progress * 100.)
		ui.txt(Vector2(left, y + 199), line, 25, ui.CYAN, ui.DISPLAY)
		ui.box(left, y + 223, 892, 5, Color("394957"))
		if phase in ["downloading", "verifying", "ready"]:
			ui.box(left, y + 223, 892 * (progress if phase == "downloading" else 1.), 5, ui.CYAN)
		for i in mini(notes.size(), 3):
			var note: String = str(notes[i])
			var width: float = ui.body.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 25).x
			var px := mini(25, floori(25. * 858. / maxf(1., width)))
			ui.slash(left, y + 267 + 43 * i, 13, 10, ui.ORANGE, 4.)
			ui.txt(Vector2(left + 27, y + 280 + 43 * i), note, px)
	else:
		ui.box(left, y + 206, 892, 1, Color("394957"))
		ui.txt(Vector2(left, y + 282), "STEAMOS     /     STABLE RELEASES", 31, ui.CYAN, ui.DISPLAY)
		ui.txt(Vector2(left, y + 335), "Updates are optional. Local rides work offline.", 24, ui.DIM)
	var message: String = error if error else MESSAGES[phase]
	ui.txt(Vector2(left, y + 434), message, 22, ui.YELLOW if error else ui.DIM)
	var action: String = {"available": "DOWNLOAD", "ready": "RESTART & PLAY", "current": "CHECK AGAIN",
		"failed": "TRY AGAIN", "space": "TRY AGAIN", "offline": "TRY AGAIN", "updated": "CONTINUE",
		"rollback": "CHECK AGAIN"}.get(phase, "")
	var back := "CANCEL" if phase in ["downloading", "preparing", "verifying"] else ("LATER" if pending else "BACK")
	if action:
		ui.slash(left - 5, y + 480, 376, 63, ui.ORANGE)
		ui.txt(Vector2(left + 183, y + 522), "A / ENTER     " + action, 28, ui.PAPER, ui.DISPLAY, 1)
	ui.txt(Vector2(left + (413. if action else 0.), y + 522), "B / ESC     " + back, 27, ui.PAPER, ui.DISPLAY)
