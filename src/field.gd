extends MeshInstance3D
const Sand = preload("res://src/sand.gd")
const GRID := 144
const NEAR_GRID := 192
const FINE_GRID := 224
# A rolling array keeps the actual cut and compaction channels in sync.
# The extra sample on two edges lets hardware bilinear filtering span seams.
const W := 24
const SIDE := Sand.TILE + 1
static var rings: ArrayMesh
static var reduced: ArrayMesh
static var shade_rings: ArrayMesh
static var shade_reduced: ArrayMesh
var caster: MeshInstance3D
var model: Sand
var revision := -1
var material: ShaderMaterial
var drift := ShaderMaterial.new()
var plants:=preload("res://src/undergrowth.gd").new()
var grass := ShaderMaterial.new()
var scrub := ShaderMaterial.new()
var gravel := ShaderMaterial.new()
var outcrops := preload("res://src/ground_material.gd").new()
var cuts := Texture2DArray.new()
var distant := preload("res://src/distant_tracks.gd").new()
var density := Texture2DArray.new()
var substrate := Texture2DArray.new()
var blank: Array[Image] = [
	Image.create(SIDE, SIDE, false, Image.FORMAT_RF),
	Image.create(SIDE, SIDE, false, Image.FORMAT_R8),
	Image.create(SIDE, SIDE, false, Image.FORMAT_RGH)
]
var occupied := {}
# One compact lookup per view. Zero means untouched, n+1 points to layer n.
# Near and distant maps are stacked so every material shares a single sampler.
var addresses := Image.create(distant.WIDTH, W + distant.WIDTH, false, Image.FORMAT_RF)
var track_layers: ImageTexture
var origin := Vector2i(10000000, 10000000)


# The 3.75 m centre covers the axles of the long-wheelbase truck at rest.
# At half cell spacing, bilinear interpolation can describe individual rut
# walls between the stored samples. The volume and contact grid are unchanged.
static func clipmap(lean := false, shadows := false) -> ArrayMesh:
	var p := PackedVector3Array()
	var idx := PackedInt32Array()
	var previous := 0
	# The depth pass samples the identical displacement shader with one
	# quad per four visible quads. Leave off the six outer rings beyond
	# 135/180 m where precomputed dune horizons already take over.
	var stride := 2 if shadows else 1
	for level in range(-2, 7 if shadows else 13):
		var width := GRID
		if level <= -1 or level == 2:
			width = NEAR_GRID
		elif level in [0, 1]:
			width = FINE_GRID
		if lean:
			# Preserve pitch at the tyres and the outer skyline. Spend fewer
			# vertices on sub-pixel relief between them.
			width = width/2 if level < 6 else width*3/4
		width /= stride
		var half := width / 2
		var hole := previous / 4
		previous = width
		var s := Sand.PITCH * .25 * (1 << (level + 2))
		# Keep the seam vertices, skip the unused interior of each ring.
		# One row of offsets is enough to stitch to the row above.
		var row := PackedInt32Array()
		row.resize(width + 1)
		for iz in range(-half, half + 1):
			var left_top := 0
			for ix in range(-half, half + 1):
				if absi(ix) < hole and absi(iz) < hole:
					continue
				var top := row[ix + half]
				var here := p.size()
				row[ix + half] = here
				p.append(Vector3(ix * s * stride, -s if shadows else s, iz * s * stride))
				if (ix > -half and iz > -half
						and (ix <= -hole or ix > hole or iz <= -hole or iz > hole)):
					idx.append(left_top)
					idx.append(top)
					idx.append(here - 1)
					idx.append(top)
					idx.append(here)
					idx.append(here - 1)
				left_top = top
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
		reduced = clipmap(true)
		shade_rings = clipmap(false,true)
		shade_reduced = clipmap(true,true)
	mesh = rings
	custom_aabb = AABB(Vector3(-7600, -160, -7600), Vector3(15200, 580, 15200))
	material = ShaderMaterial.new()
	material.shader = preload("res://shaders/sand.gdshader")
	preload("res://src/ground_material.gd").bind(material)
	material.set_shader_parameter("wind_forms", preload("res://assets/sand/ripples.png"))
	material.set_shader_parameter("mineral_grains", preload("res://assets/sand/grain.jpg"))
	material.set_shader_parameter("mineral_relief", preload("res://assets/sand/minerals.jpg"))
	material.set_shader_parameter("silt_albedo",preload("res://assets/study/silt_albedo.jpg"))
	material.set_shader_parameter("silt_n",preload("res://assets/study/silt_n.jpg"))
	material.set_shader_parameter("silt_h",preload("res://assets/study/silt_h.jpg"))
	material.set_shader_parameter("shoal_albedo",preload("res://assets/study/shoal_albedo.jpg"))
	material.set_shader_parameter("shoal_n",preload("res://assets/study/shoal_n.jpg"))
	material.set_shader_parameter("shoal_h",preload("res://assets/study/shoal_h.jpg"))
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
	plants.setup(layer,custom_aabb,grass,scrub,self)
	add_child(preload("res://src/gravel.gd").scatter(layer, custom_aabb, gravel))
	var height_data:=Sand.ContactBed.survey()
	for mat in [material,gravel,drift]:
		mat.set_shader_parameter("contact_bed",height_data)
	bind_surface("height_tex", model.texture())
	bind_surface("relief_tex", model.relief_texture())
	bind_surface("drift_tex", Sand.drift_texture())
	bind_surface("flow_tex", model.flow_texture())
	bind_surface("horizon_tex", model.shadow_texture())
	bind_surface("twilight_tex", model.twilight_texture())
	bind_surface("park_height", model.park_texture())
	bind_surface("park_light", model.light_texture())
	var slices: Array[Image] = []
	slices.resize(W * W)
	var arrays: Array[Texture2DArray] = [cuts, density, substrate]
	for i in arrays.size():
		slices.fill(blank[i])
		var atlas := arrays[i]
		var error := atlas.create_from_images(slices)
		if error != OK:
			push_error("Terrain array allocation failed (%s)" % error_string(error))
			return
	if distant.setup() != OK:
		push_error("Distant track atlas allocation failed")
		return
	track_layers = ImageTexture.create_from_image(addresses)
	bind_surface("track_layers", track_layers)
	bind_surface("distant_cuts", distant.atlas)
	bind_surface("distant_count", float(distant.WIDTH))
	bind_surface("cuts", cuts)
	bind_surface("density_grid", density)
	bind_surface("substrate_grid", substrate)
	bind_surface("patch_count", float(W))
	bind_surface("cell_pitch", Sand.PITCH)
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	caster = MeshInstance3D.new()
	caster.layers = layer
	caster.mesh = shade_rings
	caster.material_override = material
	caster.custom_aabb = AABB(Vector3(-185.,-160.,-185.),Vector3(370.,580.,370.))
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(caster)


# Sky occlusion under a body and its tires. Use the displayed axles, including
# steering and suspension history during replay. The world-space samples are
# identical for both players and are never fed back to the terrain solver.
func contact(rigs: Array) -> void:
	var anchors := PackedVector4Array()
	anchors.resize(12)
	var count := 0
	for rig in rigs:
		if not rig.visible:
			continue
		var m = rig.vehicle
		var i := 6 * count
		var p: Vector3 = rig.global_position
		var axis: Vector3 = rig.global_basis.z
		anchors[i] = Vector4(p.x, p.y, p.z, m.body_radius)
		anchors[i + 1] = Vector4(axis.x, axis.z, m.wheelbase * .71, m.com)
		for k in m.wheels.size():
			var hub: Vector3 = rig.tires[k][0].global_position
			anchors[i + 2 + k] = Vector4(hub.x, hub.y, hub.z, m.wheels[k].radius)
		count += 1
	material.set_shader_parameter("footprints", anchors)
	material.set_shader_parameter("vehicles", count)


func bind_surface(key: StringName, value: Variant):
	material.set_shader_parameter(key, value)
	drift.set_shader_parameter(key, value)
	grass.set_shader_parameter(key, value)
	scrub.set_shader_parameter(key, value)
	gravel.set_shader_parameter(key, value)


func detail(lean: bool):
	# Retain all 15 rings including the finer display mesh at the tires.
	# Only the radius of each transition changes, including the last
	# ring which still reaches past the far clip plane on both axes.
	var target := reduced if lean else rings
	if mesh!=target:
		mesh = target
		caster.mesh = shade_reduced if lean else shade_rings
		material.set_shader_parameter("ring_scale",.5 if lean else 1.)


func atmosphere(index: int):
	bind_surface("climate", index)


func sunlight(gold: float, night: float):
	bind_surface("evening", Vector2(gold, night))


func wind_at(flow: Vector4):
	drift.set_shader_parameter("flow", flow)
	grass.set_shader_parameter("flow", flow)
	scrub.set_shader_parameter("flow", flow)


static func slot(key: Vector2i) -> int:
	return posmod(key.x, W) + W * posmod(key.y, W)


func _upload(key: Vector2i) -> bool:
	var layer := slot(key)
	var result: Array[Image] = []
	for j in 2:
		for i in 2:
			var other := model.read_patch(key + Vector2i(i, j))
			if other.is_empty():
				continue
			if result.is_empty():
				for empty in blank:
					result.append(empty.duplicate())
			var area := Rect2i(0, 0, 1 if i else Sand.TILE, 1 if j else Sand.TILE)
			for channel in blank.size():
				result[channel].blit_rect(other[channel], area, Vector2i(i, j) * Sand.TILE)
	var changed := not occupied.has(layer)
	if result.is_empty():
		if changed:
			return false
		changed = true
		occupied.erase(layer)
		result = blank
	else:
		occupied[layer] = key
	cuts.update_layer(result[0], layer)
	density.update_layer(result[1], layer)
	substrate.update_layer(result[2], layer)
	return changed


func _index_tracks():
	addresses.fill(Color.BLACK)
	for layer in occupied:
		var point: Vector2i = occupied[layer] - origin
		addresses.set_pixelv(point, Color(layer+1,0,0))
	var far_area := Rect2i(distant.origin, Vector2i.ONE * distant.WIDTH)
	for layer in distant.occupied:
		var key: Vector2i = distant.occupied[layer]
		# Nearby groups may still be waiting for their first downsample.
		if far_area.has_point(key) and not distant.deferred.has(key):
			var point := key - distant.origin
			addresses.set_pixel(point.x,point.y+W,Color(layer+1,0,0))
	track_layers.update(addresses)
	bind_surface("track_origin", Vector4i(origin.x,origin.y,distant.origin.x,distant.origin.y))


func sync(pos: Vector3) -> void:
	wind_at(model.wind_frame)
	position = Vector3(pos.x, 0, pos.z)
	bind_surface("patch_center", Vector2(pos.x, pos.z))
	var center := Vector2i(floori(pos.x / Sand.SPAN), floori(pos.z / Sand.SPAN))
	var next := center - Vector2i(W / 2, W / 2)
	var reset := revision != model.revision
	plants.sync(model, Vector2(pos.x,pos.z),reset)
	var reindex: bool = distant.sync(model, center, reset) or reset or next != origin
	if reset:
		revision = model.revision
		bind_surface("weather", model.weather_texture())
		bind_surface("phase", model.phase)
	var updates := {}
	var area := Rect2i(next, Vector2i(W, W))
	if next != origin or reset:
		var prior := Rect2i(origin, area.size)
		origin = next
		for i in W:
			for j in W:
				var key := origin + Vector2i(i, j)
				if reset or not prior.has_point(key):
					updates[key] = true
	# Also refresh the neighbours that borrow a row or a column.
	for changed: Vector2i in model.dirty:
		var edges: int = model.dirty[changed]
		if area.has_point(changed):
			updates[changed] = true
		if edges & Sand.EDGE_X and area.has_point(changed+Vector2i.LEFT):
			updates[changed+Vector2i.LEFT] = true
		if edges & Sand.EDGE_Y and area.has_point(changed+Vector2i.UP):
			updates[changed+Vector2i.UP] = true
		if edges & 4 and area.has_point(changed-Vector2i.ONE):
			updates[changed-Vector2i.ONE] = true
	for key in updates:
		if _upload(key):
			reindex = true
	if reindex:
		_index_tracks()
