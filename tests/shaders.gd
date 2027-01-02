extends SceneTree
# Builds every shader without a renderer, and holds them to one rule. A direction, root or
# power without an answer is no number, and the glow makes a white spot of one such pixel.
# So a direction comes from unit() with something to fall back on, and what goes into a
# root or power is visibly not below zero: max(0.,x), or a name that got its value so.
const FOLDER := "res://shaders/"
const HOME := "unit.gdshaderinc"
const GUARD := "(max|clamp|abs|smoothstep|dot|length|exp|sqrt)\\("
# Loose soil in the air has its own guards.
const SPRAY := ["roost", "roost_shadow", "splash", "lump", "clod", "grains", "veil"]
var checks := 0
var failures := 0
var number := RegEx.create_from_string("^[0-9.]+$")
var word := RegEx.create_from_string("^\\w+$")
var guard := RegEx.create_from_string("^" + GUARD)


func check(name: String, ok: bool):
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", name)


# The end of the argument, or of the call, that starts here.
func past(line: String, from: int, call := false) -> int:
	var deep := 0
	for i in range(from, line.length()):
		if line[i] == "(":
			deep += 1
		elif line[i] == ")":
			deep -= 1
			if call and deep == 0:
				return i + 1
		if deep < 0 or (line[i] == "," and deep == 0):
			return i
	return line.length()


func not_below_zero(value: String, code: String) -> bool:
	if number.search(value):
		return true
	if word.search(value):
		return RegEx.create_from_string("\\b%s\\s*=\\s*%s" % [value, GUARD]).search(code) != null
	return guard.search(value) != null and not "-" in value.substr(past(value, 0, true))


func _init():
	var bare := RegEx.create_from_string("\\bnormalize\\(")
	var kinds := RegEx.create_from_string("#ifdef (\\w+)")
	var ask := RegEx.create_from_string("\\b(pow|sqrt|inversesqrt|log|log2)\\(")
	for file in DirAccess.get_files_at(FOLDER):
		if not file.get_extension() in ["gdshader", "gdshaderinc"]:
			continue
		var code := FileAccess.get_file_as_string(FOLDER + file)
		if file.ends_with(".gdshader"):
			# A shader that does not compile has no uniforms at all.
			var built := Shader.new()
			built.code = code + "\nuniform float built;\n"
			check("%s does not compile" % file, not built.get_shader_uniform_list().is_empty())
			# What a shader asks for but never defines makes another kind of it, as in GroundMesh.Kind.
			var names := {}
			for ask_for in kinds.search_all(code):
				names[ask_for.get_string(1)] = true
			for name in names:
				if "#define %s\n" % name in code:
					continue
				built.code = code.replace("void fragment(){", "#define %s\nvoid fragment(){" % name) + "\nuniform float built;\n"
				check("%s does not compile with %s" % [file, name], not built.get_shader_uniform_list().is_empty())
		if file == HOME or file.get_basename() in SPRAY:
			continue
		var lines := code.split("\n")
		for i in lines.size():
			var line := lines[i].get_slice("//", 0)
			if bare.search(line):
				check("%s:%d asks for a direction without unit()" % [file, i + 1], false)
			for found in ask.search_all(line):
				var value := line.substr(found.get_end(), past(line, found.get_end()) - found.get_end())
				check("%s:%d takes %s of %s, which may be below zero" % [file, i + 1, found.get_string(1), value], not_below_zero(value.strip_edges(), code))
	print("Shaders: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
