extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

const Far = preload("res://src/rendering/terrain/TrackAtlas.cs")
static var WIDTH: int = spec.GroundMeshFarWidth
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():

	var sand := Sand.new()
	expect(Far.Group(Vector2i(-1, -3)) == Vector2i(-1, -2), "floor negative patch coordinates")
	sand.resident_limit = 2
	var origin := Vector2i.ZERO
	var west := Vector2i.LEFT
	sand.get_tile(west).fill(Color(-.25, 0., 0.))
	sand.get_tile(origin).set_pixel(0, 0, Color(-.8, 0., 0.))
	sand.get_tile(Vector2i.UP).fill(Color(.17, 0., 0.))
	var edits = sand.edits
	var old := sand.encoded_patch(west)
	var reduced := {}
	var a: Image = Far.Reduce(sand.soil, west, reduced)
	var b: Image = Far.Reduce(sand.soil, origin, reduced)
	var c: Image = Far.Reduce(sand.soil, -Vector2i.ONE, reduced)
	var side = spec.SandTile / 2
	expect(is_equal_approx(a.get_pixel(side - 1, 0).r, -.25), "archived negative patch")
	expect(is_equal_approx(b.get_pixel(0, 0).r, -.05), "a one-cell rut survives the four-by-four filter")
	expect(a.get_pixel(side, 0) == b.get_pixel(0, 0), "seam across east edge")
	expect(c.get_pixel(side, side) == b.get_pixel(0, 0), "corner across both edges")
	expect(is_equal_approx(c.get_pixel(side, side - 1).r, .17), "raised berm on the seam")
	expect(reduced.size() == 3, "share reduced edges across layers")
	expect(sand.edits == edits and sand.archived.has(west) and old == sand.encoded_patch(west),
		"rendering leaves physics, resident order and stored records intact")
	expect(Far.Reduce(sand.soil, Vector2i(WIDTH, 0), {}) == null, "clear a reused layer over fresh sand")
	print("Distant tracks: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
