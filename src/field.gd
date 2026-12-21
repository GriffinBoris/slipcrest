extends MeshInstance3D
const Sand = preload("res://src/sand.gd")
const GRID := 144
const W := 12
const EXTENT := W * Sand.TILE
static var rings: ArrayMesh
var model: Sand
var revision := -1
var material: ShaderMaterial
var drift := ShaderMaterial.new()
var chart: Image
var map: ImageTexture
var origin := Vector2i(10000000, 10000000)


# Each annulus has the same vertex count. Edge vertices morph onto the next ring.
static func clipmap() -> ArrayMesh:
	var p := PackedVector3Array()
	var idx := PackedInt32Array()
	var half := GRID / 2
	for level in 12:
		var start := p.size()
		var s := Sand.PITCH * (1 << level)
		for iz in range(-half, half + 1):
			for ix in range(-half, half + 1):
				p.append(Vector3(ix * s, s, iz * s))
				if ix == half or iz == half:
					continue
				if (
					level > 0
					and ix >= -half / 2
					and ix < half / 2
					and iz >= -half / 2
					and iz < half / 2
				):
					continue
				var a := start + (iz + half) * (GRID + 1) + ix + half
				var b := a + GRID + 1
				idx.append_array(PackedInt32Array([a, a + 1, b, a + 1, b + 1, b]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = p
	arr[Mesh.ARRAY_INDEX] = idx
	var tangents := PackedFloat32Array()
	tangents.resize(4 * p.size())
	var normals := PackedVector3Array()
	normals.resize(p.size())
	normals.fill(Vector3.UP)
	for i in p.size():
		tangents[4 * i] = 1.
		tangents[4 * i + 3] = 1.
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TANGENT] = tangents
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return result


func setup(world: Sand, layer: int) -> void:
	model = world
	layers = layer
	if not rings:
		rings = clipmap()
	mesh = rings
	custom_aabb = AABB(Vector3(-6000, -160, -6000), Vector3(12000, 580, 12000))
	material = ShaderMaterial.new()
	material.shader = preload("res://shaders/sand.gdshader")
	# Two populations of world-anchored wisps, each with a 21x21 window.
	# Both views reconstruct identical cells wherever their windows overlap.
	var dust := MultiMeshInstance3D.new()
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.layers = layer
	dust.custom_aabb = custom_aabb
	dust.multimesh = MultiMesh.new()
	dust.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var ribbon := QuadMesh.new()
	ribbon.subdivide_width = 5
	dust.multimesh.mesh = ribbon
	dust.multimesh.instance_count = 2 * 21 * 21
	for i in dust.multimesh.instance_count:
		dust.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	drift.shader = preload("res://shaders/blowing_sand.gdshader")
	dust.material_override = drift
	add_child(dust)
	bind_surface("height_tex", model.texture())
	bind_surface("horizon_tex", model.shadow_texture())
	bind_surface("twilight_tex", model.twilight_texture())
	bind_surface("park_height", model.park_texture())
	bind_surface("park_light", model.light_texture())
	chart = Image.create(EXTENT, EXTENT, false, Image.FORMAT_RF)
	map = ImageTexture.create_from_image(chart)
	bind_surface("cuts", map)
	bind_surface("cell_pitch", Sand.PITCH)
	material_override = material


func bind_surface(key: StringName, value: Variant):
	material.set_shader_parameter(key, value)
	drift.set_shader_parameter(key, value)


func atmosphere(index: int):
	bind_surface("climate", index)


func sunlight(gold: float, night: float):
	bind_surface("evening", Vector2(gold, night))


func wind_at(flow: Vector4):
	drift.set_shader_parameter("flow", flow)


func sync(pos: Vector3) -> void:
	wind_at(model.wind_frame)
	position = Vector3(pos.x, 0, pos.z)
	var center := Vector2i(floori(pos.x / Sand.SPAN), floori(pos.z / Sand.SPAN))
	var next := center - Vector2i(W / 2, W / 2)
	var moved := next != origin or revision != model.revision
	if revision != model.revision:
		revision = model.revision
		bind_surface("weather", model.weather_texture())
		bind_surface("phase", model.phase)
	if moved:
		origin = next
		chart.fill(Color(Sand.ZERO, Sand.ZERO, Sand.ZERO))
		bind_surface("corner", Vector2(origin) * Sand.SPAN)
	if moved or not model.dirty.is_empty():
		var rect := Rect2i(Vector2i.ZERO, Vector2i(Sand.TILE, Sand.TILE))
		if moved:
			for i in W:
				for j in W:
					var key := Vector2i(i, j)
					if model.tiles.has(origin + key):
						chart.blit_rect(model.tiles[origin + key], rect, key * Sand.TILE)
		else:
			var limits := Rect2i(origin, Vector2i(W, W))
			var changed := false
			for key in model.dirty:
				if not limits.has_point(key):
					continue
				changed = true
				var dest: Vector2i = (key - origin) * Sand.TILE
				if model.tiles.has(key):
					chart.blit_rect(model.tiles[key], rect, dest)
				else:
					chart.fill_rect(Rect2i(dest, rect.size), Color(Sand.ZERO, Sand.ZERO, Sand.ZERO))
			if not changed:
				return
		map.update(chart)
