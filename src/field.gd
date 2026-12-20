extends MeshInstance3D
const Sand = preload("res://src/sand.gd")
const GRID := 144
const W := 8
const EXTENT := W * Sand.TILE
static var rings: ArrayMesh
var model: Sand
var material: ShaderMaterial
var chart: Image
var map: ImageTexture
var origin := Vector2i(10000000, 10000000)


# Each annulus has the same vertex count. Edge vertices morph onto the next ring.
static func clipmap() -> ArrayMesh:
	var p := PackedVector3Array()
	var idx := PackedInt32Array()
	var half := GRID / 2
	for level in 11:
		var start := p.size()
		var s := Sand.PITCH * (1 << level)
		for iz in range(-half, half + 1):
			for ix in range(-half, half + 1):
				p.append(Vector3(ix * s, s, iz * s))
				if ix == half or iz == half:
					continue
				if level > 0 and ix >= -half / 2 and ix < half / 2 and iz >= -half / 2 and iz < half / 2:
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
	material.set_shader_parameter("height_tex", model.texture())
	material.set_shader_parameter("horizon_tex", model.shadow_texture())
	material.set_shader_parameter("grain", preload("res://assets/sand/grain.jpg"))
	material.set_shader_parameter("sand_normal", preload("res://assets/sand/grain_nor.jpg"))
	material.set_shader_parameter("ripples", preload("res://assets/sand/wind.jpg"))
	material.set_shader_parameter("wind_height", preload("res://assets/sand/wind_height.png"))
	chart = Image.create(EXTENT, EXTENT, false, Image.FORMAT_RF)
	map = ImageTexture.create_from_image(chart)
	material.set_shader_parameter("cuts", map)
	material_override = material


func sync(pos: Vector3) -> void:
	position = Vector3(pos.x, 0, pos.z)
	var center := Vector2i(floori(pos.x / Sand.SPAN), floori(pos.z / Sand.SPAN))
	var next := center - Vector2i(W / 2, W / 2)
	var moved := next != origin
	if moved:
		origin = next
		chart.fill(Color(Sand.ZERO, Sand.ZERO, Sand.ZERO))
		material.set_shader_parameter("corner", Vector2(origin) * Sand.SPAN)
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
			for key in model.dirty:
				if not limits.has_point(key):
					continue
				var dest: Vector2i = (key - origin) * Sand.TILE
				if model.tiles.has(key):
					chart.blit_rect(model.tiles[key], rect, dest)
				else:
					chart.fill_rect(Rect2i(dest, rect.size), Color(Sand.ZERO, Sand.ZERO, Sand.ZERO))
		map.update(chart)
