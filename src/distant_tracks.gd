extends RefCounted

# Four 5 m simulation patches share a 10 m layer. Box filtering preserves
# the darker centre and raised shoulder of narrow tracks at grazing angles.
const Sand = preload("res://src/sand.gd")
const WIDTH := 32
const SMALL := Sand.TILE / 4
const EDGE := SMALL * 2 + 1
var blank := Image.create(EDGE, EDGE, false, Image.FORMAT_RF)
var atlas := Texture2DArray.new()
var occupied := {}
var deferred := {}
var origin := Vector2i(1000000, 1000000)


func setup() -> Error:
	var layers: Array[Image] = []
	layers.resize(WIDTH * WIDTH)
	layers.fill(blank)
	return atlas.create_from_images(layers)


static func slot(key: Vector2i) -> int:
	return posmod(key.x, WIDTH) + WIDTH * posmod(key.y, WIDTH)


func tile(world: Sand, key: Vector2i, reduced: Dictionary) -> Image:
	var target: Image
	for y in 3:
		for x in 3:
			var cell := key * 2 + Vector2i(x, y)
			if not world.tiles.has(cell) and not world.archived.has(cell):
				continue
			if not reduced.has(cell):
				var height: Image = world.read_patch(cell)[0].duplicate()
				height.resize(SMALL * 2, SMALL * 2, Image.INTERPOLATE_BILINEAR)
				height.resize(SMALL, SMALL, Image.INTERPOLATE_BILINEAR)
				reduced[cell] = height
			if target == null:
				target = blank.duplicate()
			var bounds := Rect2i(0, 0, 1 if x == 2 else SMALL, 1 if y == 2 else SMALL)
			target.blit_rect(reduced[cell], bounds, Vector2i(x, y) * SMALL)
	return target


func _upload(world: Sand, key: Vector2i, reduced: Dictionary) -> bool:
	var target := tile(world, key, reduced)
	var layer := slot(key)
	if target:
		var changed := not occupied.has(layer)
		occupied[layer] = key
		atlas.update_layer(target, layer)
		return changed
	if occupied.erase(layer):
		atlas.update_layer(blank, layer)
		return true
	return false


func sync(world: Sand, center: Vector2i, reset: bool) -> bool:
	var next := group(center) - Vector2i(WIDTH / 2, WIDTH / 2)
	var area := Rect2i(next, Vector2i(WIDTH, WIDTH))
	var moved := reset or origin != next
	# While the rider is in the same 10 m group, deferred tiles are
	# still entirely covered by the near texture. Leave that queue alone.
	if not moved and world.dirty.is_empty():
		return false
	var updates := deferred
	deferred = {}
	if reset:
		updates.clear()
	if moved:
		var previous := Rect2i(origin, area.size)
		origin = next
		for y in WIDTH:
			for x in WIDTH:
				var key := origin + Vector2i(x, y)
				if reset or not previous.has_point(key):
					updates[key] = true
	for changed: Vector2i in world.dirty:
		# Include neighbours that borrow the shared row and column.
		for delta: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.UP, -Vector2i.ONE]:
			var key := group(changed + delta)
			if area.has_point(key):
				updates[key] = true
	var reduced := {}
	for key in updates:
		if not area.has_point(key):
			continue
		# The fine atlas fully covers 42 m in every direction. Avoid
		# filtering and uploading that sand twice while either rider digs.
		# At most 3 groups plus a partial group fit inside this radius.
		var delta: Vector2i = (key - group(center)).abs()
		if maxi(delta.x, delta.y) <= 3:
			deferred[key] = true
		elif _upload(world, key, reduced):
			moved = true
	return moved


static func group(key: Vector2i) -> Vector2i:
	return Vector2i(key.x >> 1, key.y >> 1)
