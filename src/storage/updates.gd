extends RefCounted
# The managed Steam shortcut owns downloads and activation. Other exported
# copies check the same public feed and can open the fixed releases page.
const RESTART := 42
const RELEASES := "https://github.com/GriffinBoris/slipcrest/releases/latest"
const RECHECK_MS := 15 * 60 * 1000
const PENDING := ["available", "preparing", "downloading", "verifying", "ready"]
const HEADINGS := {
	"checking": "CHECKING FOR UPDATES", "current": "UP TO DATE", "available": "UPDATE REQUIRED",
	"preparing": "PREPARING DOWNLOAD", "downloading": "DOWNLOADING", "verifying": "TESTING THE BUILD",
	"ready": "RESTART REQUIRED", "starting": "STARTING UP", "updated": "UPDATE COMPLETE",
	"rollback": "UPDATE COULDN’T START", "offline": "COULDN’T REACH GITHUB",
	"failed": "UPDATE INTERRUPTED", "space": "MORE SPACE NEEDED"
}
const MESSAGES := {
	"checking": "Checking the latest stable release before you ride.",
	"current": "You have the latest release. You’re ready to ride.",
	"available": "Download the update to keep playing. Your rides and controls will be kept.",
	"preparing": "Checking free space for the new build.",
	"downloading": "Keep Slipcrest open. Quitting discards this download.",
	"verifying": "Checking the download and running a test ride. This may take a minute.",
	"ready": "Save and restart to finish. Your tracks and controls will be kept.",
	"starting": "Waiting for the new garage to open.",
	"updated": "The new garage opened successfully. You’re ready to ride.",
	"rollback": "The previous build is safe. Retry the update before riding.",
	"offline": "Retry to play online, or play locally until your connection returns.",
	"failed": "Check your connection and retry. Your installed game is unchanged.",
	"space": "Free some storage on this device, then try again."
}
const REASONS := {
	"network": "Download interrupted. Check your connection and retry.",
	"archive": "The update failed validation. Retry for a fresh copy.",
	"storage": "Couldn’t write the update. Check free space and folder access.",
	"probe": "The new build failed its test ride. Your installed game is safe."
}
var folder := ""
var web: HTTPRequest
var current: String = ProjectSettings.get_setting("application/config/version", "")
var opened := false
var phase := "checking"
var latest := ""
var notes: Array = []
var total := 0
var progress := 0.
var delay := 0.
var sent_boot := false
var guard := 0.
var error := ""
var last := ""
var automatic := true
var checked_at := -1
var waiting := 0.
var record := ""
var required := ""


func enabled() -> bool:
	return not folder.is_empty() or web != null


func locked() -> bool:
	if not enabled():
		return false
	return required != "" or phase not in ["current", "updated", "offline"]


func connect_launcher(parent: Node):
	var path := OS.get_environment("SLIPCREST_UPDATE_DIR")
	if path.is_absolute_path() and DirAccess.dir_exists_absolute(path):
		folder = path
	elif not OS.has_feature("editor"):
		web = HTTPRequest.new()
		web.body_size_limit = 16384
		web.max_redirects = 5
		web.timeout = 12.
		parent.add_child(web)
		web.request_completed.connect(_received)
	else:
		return
	begin("user://required-version")
	# The Steam launcher starts its own check, or is waiting for our boot receipt.
	if web:
		check()


func begin(path: String):
	record = ProjectSettings.globalize_path(path)
	opened = true
	guard = .35
	if FileAccess.file_exists(record):
		var saved := FileAccess.get_file_as_string(record).strip_edges()
		if valid_version(saved) and newer(saved):
			required = saved


static func valid_version(value) -> bool:
	if not value is String:
		return false
	var parts: PackedStringArray = value.split(".")
	if parts.size() != 3:
		return false
	for p in parts:
		if p.is_empty() or p.length()>5 or str(int(p))!=p or int(p)<0:
			return false
	return true


func newer(candidate: String) -> bool:
	var a := candidate.split(".")
	var b := current.split(".")
	for i in 3:
		if int(a[i]) != int(b[i]):
			return int(a[i]) > int(b[i])
	return false


func _write(target: String, value: String) -> bool:
	var file := FileAccess.open(target + ".part", FileAccess.WRITE)
	if not file:
		return false
	file.store_string(value)
	file.close()
	return DirAccess.rename_absolute(target + ".part", target) == OK


func _remember(number: String):
	if number == required and number:
		return
	required = number
	if record.is_empty():
		return
	if number:
		if not _write(record,number):
			error = "Couldn’t save update status. Check free space on this device."
	elif FileAccess.file_exists(record):
		DirAccess.remove_absolute(record)


func _request(cmd: String):
	last = ""
	waiting = 0.
	delay = 0.
	if not _write(folder.path_join("command"), cmd):
		error = "Launcher unavailable. Close and reopen Slipcrest."
		phase = "failed"
	elif cmd == "check":
		phase = "checking"
	elif cmd == "download":
		phase = "preparing"
		progress = 0.


func check(auto_close := false):
	automatic = auto_close
	opened = true
	error = ""
	guard = .35
	if web:
		phase = "checking"
		if web.request(RELEASES + "/download/update.json") != OK:
			apply_status({"phase":"offline"})
	else:
		_request("check")


func _received(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray):
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		apply_status({"phase":"offline"})
		return
	var info = JSON.parse_string(bytes.get_string_from_utf8())
	if not info is Dictionary or info.get("format")!=1 or not valid_version(info.get("version")):
		apply_status({"phase":"failed"})
		return
	info.phase = "available" if newer(info.version) else "current"
	apply_status(info)


func apply_status(status):
	var old_phase := phase
	phase = "failed"
	if status is Dictionary and status.get("phase") in HEADINGS:
		phase = status.phase
	if phase=="failed" and status is Dictionary and status.get("reason") is String:
		error = REASONS.get(status.reason,"")
	if phase in PENDING or (phase == "rollback" and status.has("version")):
		var version = status.get("version",latest)
		var changes = status.get("notes",notes)
		var size = status.get("bytes",total)
		if not valid_version(version) or not newer(version) or not changes is Array or not (size is float or size is int):
			phase = "failed"
		else:
			latest = version
			notes = changes
			total = int(size)
			_remember(latest)
	if phase in ["current","updated"]:
		_remember("")
		checked_at = Time.get_ticks_msec()
		if phase == "current" and automatic:
			opened = false
	elif phase == "offline":
		checked_at = Time.get_ticks_msec()
	if phase != "checking":
		automatic = false
	if locked() or phase in ["updated","offline"]:
		opened = true
	if old_phase != phase:
		guard = .35 if opened else 0.
	waiting = 0.


func online_check_due() -> bool:
	return enabled() and (phase == "offline" or checked_at==-1 or Time.get_ticks_msec()-checked_at>=RECHECK_MS)


func poll(dt: float, garage: bool):
	if not enabled():
		return
	guard = maxf(0.,guard-dt)
	if garage and not opened and checked_at!=-1 and Time.get_ticks_msec()-checked_at>=RECHECK_MS:
		check(true)
	if web:
		return
	if not sent_boot and Engine.get_frames_drawn() >= 2:
		sent_boot = _write(folder.path_join("booted"), current)
	if phase in ["checking","starting","preparing","downloading","verifying"]:
		waiting += dt
		var limit: float = {"starting":105.,"downloading":930.,"verifying":180.}.get(phase,24.)
		if waiting>limit:
			apply_status({"phase":"failed"})
			error = "Launcher didn’t respond. Try again or reopen Slipcrest."
	delay -= dt
	if delay > 0. or FileAccess.file_exists(folder.path_join("command")):
		return
	delay = .12
	var file := FileAccess.open(folder.path_join("state.json"), FileAccess.READ)
	if not file or file.get_length()>16384:
		return
	var data := file.get_as_text()
	if data != last:
		last = data
		apply_status(JSON.parse_string(data))
	if phase == "downloading" and total > 0:
		var archive := FileAccess.open(folder.path_join("archive"), FileAccess.READ)
		if archive:
			progress = clampf(float(archive.get_length()) / total, 0., 1.)


func badge() -> String:
	match phase:
		"available":
			return "Required   " + latest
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
	automatic = false
	error = ""


func press(cmd: String) -> String:
	if guard>0.:
		return ""
	if cmd in ["back","pause"]:
		if locked():
			return "quit" if cmd=="back" else ""
		opened = false
		return ""
	if cmd != "ok":
		return ""
	error = ""
	match phase:
		"available":
			if web:
				if OS.shell_open(RELEASES) != OK:
					error = "Open github.com/GriffinBoris/slipcrest/releases/latest to update."
			else:
				_request("download")
		"ready":
			return "restart"
		"updated":
			opened = false
		"current", "failed", "offline", "space", "rollback":
			check()
	return ""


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
	var pending := phase in PENDING
	if pending:
		var line := "VERSION   " + latest + "      /      %d MB" % ceili(total / 1000000.)
		if web:
			line = "VERSION   " + latest
		elif phase == "downloading":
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
		var title := "REQUIRED     /     " + required if required else "SLIPCREST     /     STABLE RELEASES"
		ui.txt(Vector2(left, y + 282), title, 31, ui.CYAN, ui.DISPLAY)
		var detail := "Install the latest release to play." if locked() else "Your saved rides stay on this device."
		ui.txt(Vector2(left, y + 335), detail, 24, ui.DIM)
	var message: String = error if error else MESSAGES[phase]
	if not error:
		if phase == "offline" and required:
			message = "Reconnect and retry to install the required update."
		elif phase == "available" and web:
			message = "Download the latest release, then quit and replace your copy."
	ui.txt(Vector2(left, y + 434), message, 22, ui.YELLOW if error else ui.DIM)
	var action: String = {"available": "DOWNLOAD", "ready": "RESTART & PLAY", "current": "CHECK AGAIN",
		"failed": "TRY AGAIN", "space": "TRY AGAIN", "offline": "TRY AGAIN", "updated": "CONTINUE",
		"rollback": "CHECK AGAIN"}.get(phase, "")
	if web and phase == "available":
		action = "OPEN RELEASE"
	var back := "LOCAL PLAY" if phase == "offline" else "BACK"
	if locked():
		back = "QUIT" if web else "EXIT TO STEAM"
	if action:
		ui.slash(left - 5, y + 480, 376, 63, ui.ORANGE)
		ui.txt(Vector2(left + 183, y + 522), "A / ENTER     " + action, 28, ui.PAPER, ui.DISPLAY, 1)
	ui.txt(Vector2(left + (413. if action else 0.), y + 522), "B / ESC     " + back, 27, ui.PAPER, ui.DISPLAY)
