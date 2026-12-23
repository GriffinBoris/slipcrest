extends Node3D
# An open-sided machine shop, built once. Coordinates are local to a level lift.
const Keys = preload("res://src/input/controls.gd")
const STEEL := Color("47515b")
const DARK := Color("1e2831")
const ORANGE := Color("ff4f14")
const WHITE := Color("f4edde")
var medals := []
var mats := {}
var eye := Vector3.ZERO
var turn := 0.
var tilt := 0.
var ready_bay := false


func block(p: Vector3, s: Vector3, c: Color, hot := false):
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = s
	node.mesh = mesh
	var key := Vector4(c.r, c.g, c.b, 1. if hot else 0.)
	if not mats.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = c
		mat.metallic = .33 if c == STEEL else .09
		mat.roughness = .52
		mat.emission_enabled = hot
		mat.emission = c
		mat.emission_energy_multiplier = 4.
		mats[key] = mat
	mesh.material = mats[key]
	node.position = p
	add_child(node)
	return node


func show_vehicle(sand, at: Vector2):
	visible = true
	position = Vector3(at.x, sand.base(at.x, at.y) + 4., at.y)
	if ready_bay or DisplayServer.get_name() == "headless":
		return
	ready_bay = true
	block(Vector3(0, -.304, 0), Vector3(21, .59, 19), DARK)
	for x in range(-5, 5):
		for z in range(-4, 4):
			block(
				Vector3(x * 2 + 1, -.04, z * 2 + 1),
				Vector3(1.992, .08, 1.992),
				Color("686b6a") if (x + z) % 2 else Color("656864")
			)
	for side in [-1, 1]:
		block(Vector3(2 * side, .004, 0), Vector3(.086, .006, 6.4), WHITE)
		for k in 8:
			block(Vector3(2.18 * side, .004, -3. + k * .23), Vector3(.22, .005, .103), ORANGE).rotation.y = .49
		block(Vector3(0, .004, 3.2 * side), Vector3(4.1, .006, .089), ORANGE)
		for x in [-6., 6.]:
			block(Vector3(x, 2.61, side * 6.6), Vector3(.18, 5.22, .22), STEEL)
			block(Vector3(x, .57, side * 6.6), Vector3(.24, 1.14, .28), ORANGE)
	# Slatted rear wall, service shelves and LED panels.
	for k in 70:
		block(Vector3(-6., 2.5, k * .19 - 6.55), Vector3(.09, 5, .186), DARK if k % 2 else STEEL)
	for x in [-5., -2., 1., 4.]:
		block(Vector3(x, 5.25, 0), Vector3(.15, .22, 14.), STEEL)
		block(Vector3(x, 5.11, 0), Vector3(.095, .045, 8.), WHITE, true)
	block(Vector3(0, 5.46, 0), Vector3(12.4, .12, 13.62), STEEL)
	block(Vector3(-5.91, 2., 0), Vector3(.088, .15, 13.2), ORANGE)
	var logo := Label3D.new()
	add_child(logo)
	logo.text = "MOTORSPORT"
	logo.font = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
	logo.font_size = 132
	logo.pixel_size = .004
	logo.position = Vector3(-5.84, 2.44, -1.18)
	logo.rotation.y = PI * .5
	logo.outline_size = 0
	logo.modulate = WHITE
	for n in range(-2, 3):
		var z := n * 1.85
		block(Vector3(-5.36, .58, z), Vector3(.98, 1.16, 1.83), DARK)
		block(Vector3(-5.36, 1.17, z), Vector3(1.06, .065, 1.86), STEEL)
		for j in 5:
			block(
				Vector3(-4.86, .19 + .2 * j, z),
				Vector3(.04, .173, 1.74),
				ORANGE if n % 2 else STEEL
			)
			block(Vector3(-4.823, .25 + .2 * j, z), Vector3(.041, .023, 1.12), WHITE)
	for k in 3:
		var center := Vector3(-5.22, 1.23, .66 - k * .66)
		medals.append(
			[
				block(center, Vector3(.23, .092, .32), DARK),
				block(center + Vector3.UP * .2, Vector3(.06, .39, .11), Color("eca746")),
				block(center + Vector3.UP * .44, Vector3(.11, .19, .19), Color("ffca57"), true)
			]
		)
		medals[k][2].rotation.x = PI / 4.
	for z in [-3., 3.]:
		var light := OmniLight3D.new()
		light.position = Vector3(2., 3.87, z)
		light.light_color = Color("ffe8cf") if z < 0. else Color("deebff")
		light.light_energy = 5.6
		light.omni_range = 10.
		light.shadow_enabled = true
		add_child(light)


func award(count: int):
	for k in medals.size():
		for part in medals[k]:
			part.visible = k < count


func orbit(cam, t: float, m, lab := false):
	if lab:
		# Leave the entire wheel line above the plot. A stable camera
		# makes the difference between two damper settings readable.
		var distance := 14.4 if m.kind==m.TRUCK else (11.2 if m.caged() else 9.7)
		cam.position=position+Vector3(distance*.953,1.55,distance*.303)
		cam.look_at(position+Vector3.UP*1.04,Vector3.UP)
		cam.rotate_y(.211)
		cam.rotate_object_local(Vector3.RIGHT,-.137)
		cam.fov=33.
		cam.far=5400.
		return
	var angle := 1.18 + sin(t * .34) * .5
	var d := 9.3 if m.kind == m.TRUCK else (7.12 if m.caged() else 5.2)
	cam.position = position + Vector3(d * sin(angle), 1.52 + .36 * sin(t * .31), d * cos(angle))
	cam.look_at(position + Vector3.UP * (1. if m.caged() else .88), Vector3.UP)
	cam.rotate_y(.177)
	cam.fov = 33.
	cam.far = 5400.


func walk_start():
	eye = Vector3(3.48, 1.5, 3.94)
	turn = .724
	tilt = -.135


func walk(cam, id: int, dt: float, m):
	var motion := Vector2.ZERO
	var look := Vector2.ZERO
	if id < 0:
		motion = Vector2(Keys.key(KEY_D) - Keys.key(KEY_A), Keys.key(KEY_S) - Keys.key(KEY_W))
		look = Vector2(
			Keys.key(KEY_LEFT) - Keys.key(KEY_RIGHT), Keys.key(KEY_UP) - Keys.key(KEY_DOWN)
		)
	else:
		motion = Vector2(
			Keys.axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_X)),
			Keys.axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
		)
		look = -Vector2(
			Keys.axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X)),
			Keys.axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y))
		)
	turn += look.x * dt * 2.15
	tilt = clampf(tilt + look.y * dt * 1.65, -1.27, .76)
	var next := (
		eye + Basis(Vector3.UP, turn) * Vector3(motion.x, 0, motion.y).limit_length() * dt * 2.84
	)
	next = next.clamp(Vector3(-4.47, 1.5, -5.96), Vector3(5.6, 1.5, 5.96))
	if absf(next.x) > m.body_radius + .32 or absf(next.z) > m.body_reach + m.body_radius + .51:
		eye = next
	cam.position = position + eye
	cam.rotation = Vector3(tilt, turn, 0.)
	cam.fov = 69.
