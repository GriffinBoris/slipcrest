extends Node3D

# The dragged vehicle has to pass between the two marker poles with real
# strap load on the approach. A free respawn never counts as a rescue.
const FINISH := 9.144
const HALF_WIDTH := 4.25
const LEAD := 6.5
var driver := 0
var elapsed := 0.
var started := false
var finished := false
var pulled := false
var invalid := false
var time_left := 0.
var progress := 0.
var flags := []
var distance := FINISH
const Parks = preload("res://src/parks.gd")
var origin := Vector2.ZERO


func reset(pilot: int, world, length_index := 0):
	origin = [Vector2.ZERO, Parks.SITES[1], Parks.SITES[4]][length_index]
	var goal: float = FINISH * [1., 3., 6.][length_index]
	if distance != goal:
		distance = goal
		for child in get_children():
			child.free()
		flags.clear()
	driver = pilot
	elapsed = 0.
	started = false
	finished = false
	pulled = false
	invalid = false
	time_left = 0.
	progress = 0.
	if DisplayServer.get_name() == "headless":
		return
	if flags.is_empty():
		make_gate(world)
	visible = true
	sync(world.clock)


func tick(dt: float, riders: Array, strap) -> bool:
	time_left = maxf(0., time_left - dt)
	if finished or invalid:
		return false
	var back = riders[1 - driver]
	if riders[0].disabled > 0 or riders[1].disabled > 0:
		invalid = true
		return false
	var relative: Vector2 = Vector2(back.p.x, back.p.z) - origin
	progress = clampf(relative.y / distance, 0., 1.)
	if not started:
		if not strap.attached:
			return false
		started = true
	elapsed += dt
	if strap.attached and strap.tension > .025 and relative.y < 2.:
		pulled = true
	if relative.y >= distance:
		if not pulled or not strap.attached or absf(relative.x) > HALF_WIDTH or back.bogged:
			invalid = true
			return false
		finished = true
		time_left = 5.
		return true
	return false


func _part(mesh: Mesh, at: Vector3, tint: Color, parent: Node3D) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = .61
	# Fade a gate that falls between a chase camera and the pair. Each
	# viewport uses its own distance so the other player keeps their gate.
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER
	mat.distance_fade_min_distance = 4.
	mat.distance_fade_max_distance = 6.
	item.material_override = mat
	parent.add_child(item)
	item.position = at
	return item


func make_gate(world):
	for side in [-1., 1.]:
		var x: float = side * HALF_WIDTH
		var pole := Node3D.new()
		add_child(pole)
		pole.position = Vector3(
			origin.x + x, world.height(origin.x + x, origin.y + distance), origin.y + distance
		)
		var shaft := CylinderMesh.new()
		shaft.top_radius = .024
		shaft.bottom_radius = .039
		shaft.height = 3.55
		_part(shaft, Vector3.UP * 1.5, Color("232732"), pole)
		for i in 3:
			var stripe := CylinderMesh.new()
			stripe.top_radius = .042
			stripe.bottom_radius = .042
			stripe.height = .22
			_part(stripe, Vector3.UP * (.26 + .52 * i), Color("ff6017"), pole)
		var pivot := Node3D.new()
		pole.add_child(pivot)
		pivot.position.y = 3.21
		flags.append(pivot)
		var cloth := BoxMesh.new()
		cloth.size = Vector3(1.06, .63, .013)
		var orange := Color("ff521b")
		_part(cloth, Vector3(side * .53, -.315, 0.), orange, pivot)
		for i in 6:
			for j in 3:
				if (i + j) % 2 == 0:
					var check := BoxMesh.new()
					check.size = Vector3(.148, .148, .016)
					_part(
						check,
						Vector3(side * (.152 + .148 * i), -.166 - j * .148, 0.),
						Color("141a24"),
						pivot
					)


func sync(t: float):
	for i in flags.size():
		var flag: Node3D = flags[i]
		flag.rotation.y = (-1. if i else 1.) * (.45 + .14 * sin(t * 4.3 + i) + .07 * sin(t * 11.))
