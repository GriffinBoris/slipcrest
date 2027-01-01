extends SceneTree
# Does a wall keep its shape while a rider comes up to it? Needs a real renderer.
# A camera stands still in front of a mesa, one of its broken slopes, a lava cliff, a quarry
# face, a crest of a dune and the bank of a river, and only the ground is told that the rider
# comes from 600 m to 20 m. So whatever moves in the picture is the ground itself. It looks at
# the place from the front and then almost along it, at a slice of six metres. The outline is
# read from every picture and turned into pixels as the rider would see them, 1080 lines at 62
# degrees.
# Then it looks at whole places from above their rim, under a light from the side. Benches and
# walls in there can fold without moving any outline against the sky.
# godot -s tests/outlines.gd -- [mesa] [slope] [lava] [quarry] [dune] [bank] [benches] [pit] [canyon] [rim] [lean] [stills=folder]
const Game = preload("res://src/main.tscn")
const FOLDS := 3.   # Hundredths of a picture
const FOCAL := 540. / tan(deg_to_rad(31.))
const PLAIN := """void fragment(){
	vec2 off=abs(vec2(dot(wp.xz-sight.xy,facing_way),dot(wp.xz-sight.xy,vec2(facing_way.y,-facing_way.x))));
	if(off.x>sight.z || off.y>sight.w)discard;
	ALBEDO=vec3(1.);
}
"""
const LIT := """void fragment(){
	vec3 flat_up=normalize(cross(dFdy(wp),dFdx(wp)));
	ALBEDO=vec3(.08+.9*max(0.,dot(flat_up*sign(flat_up.y),facing_light)));
}
"""
# Whole places: their middle and how many metres the picture is high.
const PLACES := {
	"benches": [Vector2(-520, 690), 170.],
	"pit": [Vector2(-140, 404), 170.],
	"canyon": [Vector2(520, 1920), 300.],
	"rim": [Vector2(-1339, 317), 420.],
}
# Where to look for the steepest place, how far around it, and how many metres the picture is high.
const SIGHTS := {
	"mesa": [Rect2(-500, 1260, 1600, 940), 30., 50.],
	"slope": [Rect2(-500, 1260, 1600, 940), 30., 50.],
	"lava": [Rect2(-2100, -100, 1500, 1100), 30., 50.],
	"quarry": [Rect2(-700, 600, 380, 380), 24., 40.],
	"dune": [Rect2(1200, -500, 560, 760), 30., 30.],
	"bank": [Rect2(-560, -900, 400, 400), 8., 10.],
}
var isle = preload("res://tests/IslandFixture.cs").new()
var g
var lens: Camera3D
var skin: ShaderMaterial
var plain: Shader
var lit: Shader
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func option(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(name + "="):
			return arg.get_slice("=", 1)
	return fallback


func rise(p: Vector2, wide: float) -> Vector2:
	return Vector2(isle.Height(p + Vector2(wide, 0)) - isle.Height(p - Vector2(wide, 0)),
		isle.Height(p + Vector2(0, wide)) - isle.Height(p - Vector2(0, wide))) / (2. * wide)


# The steepest place of a kind of ground, or for a dune the sharpest crest.
func find(name: String) -> Vector2:
	var area: Rect2 = SIGHTS[name][0]
	var best := area.get_center()
	var most := 0.
	var pitch := 6. if name in ["bank", "slope"] else 12.
	for i in int(area.size.x / pitch):
		for j in int(area.size.y / pitch):
			var p := area.position + Vector2(i, j) * pitch
			var score := rise(p, 5.).length()
			match name:
				"slope":
					# Where a bed stands out furthest from a broken wall.
					score = g.sand.height(p.x, p.y) - g.sand.base(p.x, p.y)
				"lava":
					score *= isle.Share(p, 4)
				"dune":
					score = (isle.Height(p) - .25 * (isle.Height(p + Vector2(14, 0)) + isle.Height(p - Vector2(14, 0)) + isle.Height(p + Vector2(0, 14)) + isle.Height(p - Vector2(0, 14)))) * isle.Share(p, 0)
				"bank":
					score = rise(p, 1.5).length() * float(isle.Height(p) < 40.) * isle.Moisture(p)
			if score > most:
				most = score
				best = p
	return best


# The top edge of the ground in every eighth column, in metres.
func outline(high: float) -> PackedFloat32Array:
	await RenderingServer.frame_post_draw
	var image: Image = lens.get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_L8)
	var data := image.get_data()
	var wide := image.get_width()
	var lines := image.get_height()
	var edge := PackedFloat32Array()
	for x in range(4, wide, 8):
		var y := 0
		while y < lines and data[y * wide + x] < 100:
			y += 6
		while y > 0 and y < lines + 6 and data[mini(y - 1, lines - 1) * wide + x] >= 100:
			y -= 1
		# The smoothed edge shows which part of the last pixel is covered.
		edge.append(NAN if y >= lines or y == 0 else high * (.5 - (y - data[(y - 1) * wide + x] / 211.) / lines))
	return edge


# How far each point of one outline lies from the nearest point of another, in metres.
func apart(from: PackedFloat32Array, to: PackedFloat32Array, wide: float, most: float) -> Array:
	var reach := mini(24, 1 + int(most / wide))
	var found := []
	for k in range(2, from.size() - 2):
		# Not where it leaves the picture.
		if is_nan(from[k - 2] + from[k] + from[k + 2] + to[k - 2] + to[k] + to[k + 2]):
			continue
		var near := INF
		for j in range(maxi(1, k - reach), mini(to.size(), k + reach + 2)):
			if is_nan(to[j]) or is_nan(to[j - 1]):
				continue
			var a := Vector2((j - 1 - k) * wide, to[j - 1] - from[k])
			var along := Vector2(wide, to[j] - to[j - 1])
			near = minf(near, (a + along * clampf(-a.dot(along) / along.length_squared(), 0., 1.)).length_squared())
		if near < INF:
			found.append(sqrt(near))
	found.sort()
	return found


# Tells the ground where the rider is.
func stand(at: Vector2):
	g.fields[0].position = Vector3(at.x, 0., at.y)
	g.fields[0].bind_surface("patch_center", at)


# How much of a place looks different from there than from 120 m, in hundredths of the picture.
func fold(name: String, lean: bool, turn: float):
	skin.shader = lit
	var at: Vector2 = PLACES[name][0]
	var high: float = PLACES[name][1]
	var way := Vector2.from_angle(turn)
	var middle := Vector3(at.x, isle.Height(at), at.y)
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.size = high
	lens.far = 4000.
	lens.global_transform = Transform3D(Basis(), middle + Vector3(-way.x, .55, -way.y) * 700.).looking_at(middle)
	skin.set_shader_parameter("facing_light", (lens.global_basis.x + .7 * Vector3.UP).normalized())
	var ways := [600., 500., 400., 320., 250., 200., 160.]
	var shots := []
	for far in ways + [120.]:
		stand(at - way * far)
		for i in 2:
			await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = lens.get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_L8)
		shots.append(image)
		if option("stills", "") != "":
			image.save_jpg("%s/%s%s-%d-%03d.jpg" % [option("stills", ""), name, "-lean" if lean else "", rad_to_deg(turn), far], .9)
	var worst := 0.
	var worst_at := 0.
	var table := ""
	for i in ways.size():
		# As many lines as the rider would see of it from there.
		var lines := mini(shots[i].get_height(), int(high * FOCAL / ways[i]))
		var seen := []
		for image in [shots[i], shots[-1]]:
			var small: Image = image.duplicate()
			small.resize(lines * image.get_width() / image.get_height(), lines, Image.INTERPOLATE_TRILINEAR)
			seen.append(small.get_data())
		var other := 0
		for k in seen[0].size():
			other += int(absi(seen[0][k] - seen[1][k]) > 30)
		var share: float = 100. * other / seen[0].size()
		table += " %d m %.1f," % [ways[i], share]
		if share > worst:
			worst = share
			worst_at = ways[i]
	checks += 1
	if worst > FOLDS * (2. if lean else 1.):
		failures += 1
		printerr("FAIL %s folds" % name)
	print("%s%s seen towards %d: up to %.1f %% look different, at %d m.%s" % [name, " lean" if lean else "", rad_to_deg(turn), worst, worst_at, table])


func measure(name: String, lean: bool, side: bool):
	var at := find(name)
	skin.shader = plain
	var way := rise(at, 5.).normalized()
	# Up to the rim, where the wall ends against the sky.
	for i in 40:
		if name in ["dune", "slope"] or rise(at, 2.).dot(way) < .6:
			break
		at += way
	var high: float = SIGHTS[name][2]
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.size = high
	var middle := Vector3(at.x, isle.Height(at) - .25 * high, at.y)
	var front := Vector3(way.x, 0., way.y)
	# Not quite along it, or the slice would be thinner than a pixel.
	var eye := front.rotated(Vector3.UP, deg_to_rad(78.)) if side else front
	lens.global_transform = Transform3D(Basis(), middle - eye * 150.).looking_at(middle)
	skin.set_shader_parameter("sight", Vector4(at.x, at.y, SIGHTS[name][1], 3. if side else SIGHTS[name][1]))
	skin.set_shader_parameter("facing_way", way)
	var ways := PackedFloat32Array()
	var edges := []
	var far := 600.
	while far > 20.:
		stand(at - way * far)
		await process_frame
		edges.append(await outline(high))
		ways.append(far)
		if option("stills", "") != "" and ways.size() % 18 == 1:
			lens.get_viewport().get_texture().get_image().save_jpg("%s/%s%s%s-%03d.jpg" % [option("stills", ""), name, "-lean" if lean else "", "-side" if side else "", int(far)], .9)
		far /= 1.04
	var last: PackedFloat32Array = edges[-1]
	var off := 0.
	var off_at := 0.
	var steps := []
	var table := ""
	var wide := 8. * high / lens.get_viewport().get_visible_rect().size.y
	for i in ways.size():
		var errors := apart(edges[i], last, wide, 4.)
		if errors.is_empty():
			continue
		var worst: float = errors[int(errors.size() * .95)] * FOCAL / ways[i]
		if worst > off:
			off = worst
			off_at = ways[i]
		# Half a metre from one frame to the next, at 30 m/s.
		var moves := apart(edges[i], edges[maxi(0, i - 1)], wide, 2.)
		if i > 0 and moves:
			steps.append(moves[int(moves.size() * .95)] / (ways[i - 1] - ways[i]) * .5 * FOCAL / ways[i])
		if i % 9 == 0:
			table += " %d m %.1f," % [ways[i], worst]
	checks += 1
	# A cell of the lean mesh covers twice as much of the picture.
	if off > (16. if lean else 8.):
		failures += 1
		printerr("FAIL %s changes its shape" % name)
	if steps.is_empty():
		failures += 1
		print("FAIL %s shows no outline" % name)
		return
	steps.sort()
	print("%s%s%s at %s: off by up to %.1f px at %d m, moves up to %.2f px a frame, mean %.2f.%s" % [name, " lean" if lean else "", " from the side" if side else "", at.round(), off, off_at, steps[-1], steps.reduce(func(a, b): return a + b) / steps.size(), table])


func run():
	root.unfocusable = true
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	for i in 20:
		await process_frame
	while g.get("loading") and g.loading:
		await process_frame
	g.garage()
	g.weather = 0
	root.set_meta("blind", true)
	g.launch()
	g.ui.visible = false
	g.set_process(false)
	for i in 14:
		g.advance(1. / 60., [[0., 0., 0., 0., 0., false]])
		g.update_scene(1. / 60.)
		await process_frame
	root.set_meta("blind", false)
	lens = g.cameras[0]
	lens.get_viewport().msaa_3d = Viewport.MSAA_8X
	var env: Environment = g.desert.env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.glow_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	for node in g.find_children("*", "GeometryInstance3D", true, false):
		if node != g.fields[0] and node.material_override != g.fields[0].material:
			node.layers = 0
	# The ground without light, and only around the place that is measured.
	skin = g.fields[0].material
	var code: String = skin.shader.code
	var start := code.find("void fragment(){")
	var end := code.find("\n}", start) + 3
	code = (code.substr(0, start) + "@" + code.substr(end)).replace("outside_view(p-", "false && outside_view(p-")
	var finish := code.find("void light(){")
	code = code.substr(0, finish).replace("cull_back", "cull_disabled").replace("shader_type spatial;", "shader_type spatial;\nrender_mode unshaded;\nuniform vec4 sight;\nuniform vec2 facing_way;\nuniform vec3 facing_light;")
	plain = Shader.new()
	plain.code = code.replace("@", PLAIN)
	lit = Shader.new()
	lit.code = code.replace("@", LIT)
	var parts := Array(OS.get_cmdline_user_args()).filter(func(a): return SIGHTS.has(a) or PLACES.has(a))
	for name in parts if parts else SIGHTS.keys() + PLACES.keys():
		for lean in [false, true] if "both" in OS.get_cmdline_user_args() else ["lean" in OS.get_cmdline_user_args()]:
			g.fields[0].detail(lean)
			if option("rings", "") != "":
				g.fields[0].mesh = g.fields[0].Concentric(PackedInt32Array(Array(option("rings", "").split(",")).map(func(w): return int(w))), false)
			if PLACES.has(name):
				for turn in [0., 2.2, 4.3]:
					await fold(name, lean, turn)
				continue
			# The lava cliff and the bank go on uphill. From the front they have no end against the sky.
			for side in [true] if name in ["lava", "bank"] else [false, true]:
				await measure(name, lean, side)
	g.free()
	print("Outlines: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
