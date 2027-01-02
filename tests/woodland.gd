extends SceneTree

const Survey = preload("res://tests/ForestFixture.cs")
static var Sand = load("res://src/simulation/terrain/Sand.cs")
# In the wet woods beside Fern River.
const WOODS := Vector2(-400.,-700.)

var lab := Survey.new()
var road := preload("res://tests/IslandFixture.cs").new()
const FERN_ROAD := 14
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok:bool, label:String):
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1


func run():
	var children := root.get_child_count()
	exercise()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Woodland: %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))


func exercise():
	var library:MeshLibrary = load("res://assets/ground/woodland.res")
	expect(library.get_item_list().size()==23,"six trees, four clumps and two shrubs, six light trees and five pieces of broken wood")
	for id in 6:
		var near:AABB = library.get_item_mesh(id).get_aabb()
		var light:AABB = library.get_item_mesh(12+id).get_aabb()
		expect(near.size.y>8 and absf(near.size.y-light.size.y)<.6,"tree %d is %.1f m high, and its light form %.1f m"%[id,near.size.y,light.size.y])
	far_forms()
	survey()


# Every plant has nine stored views. The importer must cut the atlas into the
# rows that the table of sizes counts on, or plants show each other's pictures.
func far_forms():
	var table := FileAccess.get_file_as_string("res://shaders/stand_forms.gdshaderinc")
	var forms := table.get_slice("FORM_SIZE[",1).get_slice("]",0).to_int()
	var layers := 0
	for sheet in ["trees","scrub"]:
		var paint: TextureLayered = load("res://assets/ground/%s.png"%sheet)
		var shape: TextureLayered = load("res://assets/ground/%s_form.png"%sheet)
		expect(paint.get_layers()==shape.get_layers(),"pigment and shape of the %s share layers"%sheet)
		layers += paint.get_layers()
	expect(forms==25 and layers==9*forms,"nine views of each far form")


func survey():
	var sand = Sand.Create(0)
	var size:int = lab.CellSize
	var center := Vector2i(floori(WOODS.x/size),floori(WOODS.y/size))
	var count := 0
	var safe := true
	var clear_lane := true
	var lifted := 0.
	var sunk := 0.
	for x in range(-5,6):
		for y in range(-3,6):
			for t in lab.Grove(center+Vector2i(x,y)):
				count += 1
				var p := Vector2(t.x,t.z)
				# The bed under a trunk rises and falls with the loam. Roots may go
				# into a hummock but must never hang over a hollow.
				var bed: float = sand.base(t.x,t.z)+sand.sheet(t.x,t.z).x
				lifted = maxf(lifted,t.y-bed)
				sunk = maxf(sunk,bed-t.y)
				safe = safe and sand.base(t.x,t.z)>1. and not lab.Clear(p,0.)
	for i in 65:
		clear_lane = clear_lane and lab.Clear(road.Point(FERN_ROAD,40.+6.*i),1.8)
	expect(count>110,"%d trees in the woods by the river"%count)
	print("  %d trunks, %.3f m above and %.3f m below the bed at worst" % [count,lifted,sunk])
	expect(safe and lifted<.005 and sunk<.24,"grounded trunks")
	expect(clear_lane,"no trunk stands on a track")
