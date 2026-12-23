extends RefCounted
# Demo district. A single distance field drives the tire-contact and shading
# paths. The route is only bound on the regular, unshifted survey seed.
const KNOTS=preload("res://src/delivery/roads.gd").LEGS
const STOPS=[Vector2(-214,-238),Vector2(16,42),Vector2(338,370),Vector2(-484,390)]
const LABEL=["Copper Wells","Redwind Mill","Iron Cut","Six Pack"]
const PLAN=[1,2,0]
const WORK=["Fit the pump belt","Collect the ore samples","Deliver the samples"]
const REST=["Wind pump running","Samples on board","Shift complete"]
const STARTS=[Vector2(-214,-265),Vector2(15,16),Vector2(338,337),Vector2(-484,390)]
const HOLD=1.18
const Route = preload("res://src/delivery/DeliveryRoute.cs")


static func create() -> Route:
	var route := Route.new()
	route.Build(KNOTS, PackedVector2Array(STOPS), PackedInt32Array(PLAN), PackedStringArray(REST))
	return route


static func attach(route: Route, game):
	game.sand.haul = route
	for field in game.fields:
		for mat in [field.material, field.gravel, field.drift]:
			mat.set_shader_parameter("haul_roads", true)
			mat.set_shader_parameter("road_map", route.Texture())


static func tick(route: Route, game, dt: float):
	route.Tick(game.riders[0].physics, game.sand.soil, dt, game.session.riders if game.session.playing else null)


static func drop(route: Route, game, which: int):
	game.clear_fall(0)
	game.riders[0].spawn(STARTS[which])
	game.cameras[0].initialized = false
	route.Drop(which == 3, game.riders[0].p.z, LABEL[which])


static func objective(r: Route) -> String:
	if r.sprint:
		if r.passed < 6:
			return "Six Pack    /    %d of 6 jumps    /    %.1f s air" % [r.passed, r.air]
		return "Six Pack complete   /   %.1f s air" % r.air
	if r.stage == 3:
		return "Shift complete    /    Map for another run"
	return WORK[r.stage] + "    /    " + LABEL[r.target()]
