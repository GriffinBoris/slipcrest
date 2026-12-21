extends SceneTree

const Far = preload("res://src/distant_tracks.gd")
const Sand = preload("res://src/sand.gd")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var field := Far.new()
	var sand := Sand.new()
	expect(Far.group(Vector2i(-1, -3)) == Vector2i(-1, -2), "floor negative patch coordinates")
	var slots := {}
	for y in range(-13, Far.WIDTH - 13):
		for x in range(-26, Far.WIDTH - 26):
			slots[Far.slot(Vector2i(x, y))] = true
	expect(slots.size() == Far.WIDTH * Far.WIDTH, "no layer collisions within the visible window")
	sand.resident_limit = 2
	var origin := Vector2i.ZERO
	var west := Vector2i.LEFT
	sand.get_tile(west).fill(Color(-.25, 0., 0.))
	sand.get_tile(origin).set_pixel(0, 0, Color(-.8, 0., 0.))
	sand.get_tile(Vector2i.UP).fill(Color(.17, 0., 0.))
	var edits := sand.edits
	var old := sand.encoded_patch(west)
	var reduced := {}
	var a := field.tile(sand, west, reduced)
	var b := field.tile(sand, origin, reduced)
	var c := field.tile(sand, -Vector2i.ONE, reduced)
	var side := Far.EDGE - 1
	expect(is_equal_approx(a.get_pixel(side - 1, 0).r, -.25), "archived negative patch")
	expect(is_equal_approx(b.get_pixel(0, 0).r, -.05), "a one-cell rut survives the four-by-four filter")
	expect(a.get_pixel(side, 0) == b.get_pixel(0, 0), "seam across east edge")
	expect(c.get_pixel(side, side) == b.get_pixel(0, 0), "corner across both edges")
	expect(is_equal_approx(c.get_pixel(side, side - 1).r, .17), "raised berm on the seam")
	expect(reduced.size() == 3, "share reduced edges across layers")
	expect(sand.edits == edits and sand.archived.has(west) and old == sand.encoded_patch(west),
		"rendering leaves physics, resident order and stored records intact")
	expect(field.tile(sand, Vector2i(Far.WIDTH, 0), {}) == null, "clear a reused layer over fresh sand")
	print("Distant tracks: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
