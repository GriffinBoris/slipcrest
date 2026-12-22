extends SceneTree

# Run with graphics to verify both views and all three texture arrays, including the
# borrowed samples on seams and reuse of a layer after a full window's travel.
const Game = preload("res://src/main.tscn")
const Field = preload("res://src/field.gd")
var failures := 0
var checks := 0


func _initialize():
	run.call_deferred()


func check(field: Field, pos: Vector2i, point: Vector2i, cut: float, compaction: float):
	var i := Field.slot(pos)
	var h := field.cuts.get_layer_data(i).get_pixelv(point).r
	var d := field.density.get_layer_data(i).get_pixelv(point).r
	checks += 1
	if absf(h - cut) > .000001 or absf(d - compaction) > .005:
		failures += 1
		printerr("FAIL ", pos, " ", point, " cut ", h, " compaction ", d)


func check_floor(field: Field, pos: Vector2i, point: Vector2i, present: bool):
	var sample := field.substrate.get_layer_data(Field.slot(pos)).get_pixelv(point)
	var floor_depth := .185 if present else 0.
	var pressure := .73 if present else 0.
	checks += 1
	if absf(sample.r - floor_depth) > .0002 or absf(sample.g - pressure) > .005:
		failures += 1
		printerr("FAIL substrate ", pos, " ", point, " ", sample)


func check_art(field: Field):
	var common = field.material.get_shader_parameter("contact_bed")
	checks+=1
	if (not common or common != Field.Sand.ContactBed.survey()
			or field.gravel.get_shader_parameter("contact_bed")!=common
			or field.drift.get_shader_parameter("contact_bed")!=common):
		failures+=1
		printerr("FAIL surface, gravel and drifting sand use different heights")
	for key in ["aggregate_map","relief_map"]:
		var layers: TextureLayered = field.material.get_shader_parameter(key)
		checks+=1
		if (not layers or layers.get_width()!=2048 or layers.get_height()!=2048
				or layers.get_layers()!=5 or not layers.has_mipmaps()
				or field.gravel.get_shader_parameter(key)!=layers
				or field.caster.material_override!=field.material):
			failures+=1
			printerr("FAIL missing or unshared ground layers ",key)
	var flow: Texture2D = field.material.get_shader_parameter("flow_tex")
	checks += 1
	if not flow or flow.get_width() != 256 or flow.get_height() != 256:
		failures += 1
		printerr("FAIL wind controls missing")
	var wind: Texture2D = field.material.get_shader_parameter("wind_forms")
	checks += 1
	if not wind or wind.get_width() != 1024 or wind.get_height() != 1024:
		failures += 1
		printerr("FAIL wind bed missing")
	checks += 1
	if (
		field.gravel.get_shader_parameter("cuts") != field.cuts
		or field.gravel.get_shader_parameter("density_grid") != field.density
		or field.gravel.get_shader_parameter("patch_center") != Vector2(field.position.x, field.position.z)
	):
		failures += 1
		printerr("FAIL moving stones read a stale region")
	checks += 1
	var points: PackedVector3Array = field.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	# The quarter-pitch ring is nested inside the existing half-pitch ring.
	var next := (Field.NEAR_GRID + 1) * (Field.NEAR_GRID + 1)
	if not is_equal_approx(points[next+1].x - points[next].x, Field.Sand.PITCH * .5):
		failures += 1
		printerr("FAIL half pitch ring")
	for key in ["shoal_n","shoal_albedo","shoal_h","silt_n","silt_albedo","silt_h"]:
		var scan: Texture2D = field.material.get_shader_parameter(key)
		checks += 1
		if not scan or scan.get_width()!=2048 or scan.get_height()!=2048:
			failures += 1
			printerr("FAIL missing bed scan ",key)
	checks += 1
	if not is_equal_approx(points[1].x - points[0].x, Field.Sand.PITCH * .25):
		failures += 1
		printerr("FAIL inner terrain spacing")
	var fine: Texture2D = field.material.get_shader_parameter("mineral_relief")
	var loose: Texture2D = field.material.get_shader_parameter("mineral_grains")
	checks += 1
	if not fine or not loose or fine.get_width() != 2048 or loose.get_width() != 1024:
		failures += 1
		printerr("FAIL mineral data missing")
	checks += 1
	if field.grass.get_shader_parameter("cuts") != field.cuts or (
		field.grass.get_shader_parameter("density_grid") != field.density
	):
		failures += 1
		printerr("FAIL foliage has the wrong terrain window")
	checks += 1
	if field.grass.get_shader_parameter("flow") != field.model.wind_frame or (
		field.grass.get_shader_parameter("patch_center") != Vector2(field.position.x, field.position.z)
	):
		failures += 1
		printerr("FAIL foliage has stale wind or position")


func run():
	if DisplayServer.get_name() == "headless":
		printerr("Run this test with a graphics device")
		quit(2)
		return
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.layout = 1
	g.launch()
	g.set_process(false)
	# Rendering should only be scaled once, even on Performance. The panel
	# uses canvas units and the viewport must use the real window pixels.
	g.high = false
	g.prefs.scale = .80
	g.resize()
	for view in g.views:
		checks += 1
		if (absi(view.size.x*2-root.size.x)>2 or absi(view.size.y-root.size.y)>1
				or not is_equal_approx(view.scaling_3d_scale,.80)):
			failures += 1
			printerr("FAIL split rendering scaled twice ",view.size," ",root.size)
	g.high = true
	g.prefs.scale = 1.
	g.resize()
	# The positions sent to both views are the actual rendered tire hubs.
	var original: PackedVector4Array = g.fields[0].material.get_shader_parameter("footprints")
	for field in g.fields:
		var packet: PackedVector4Array = field.material.get_shader_parameter("footprints")
		checks += 1
		if packet != original or packet.size() != 12 or field.material.get_shader_parameter("vehicles") != 2:
			failures += 1
			printerr("FAIL split contact shading")
		for i in g.rigs.size():
			var rig = g.rigs[i]
			for k in rig.tires.size():
				checks += 1
				var axle: Vector3 = rig.tires[k][0].global_position
				var expected := Vector4(axle.x, axle.y, axle.z, rig.vehicle.wheels[k].radius)
				if not packet[i * 6 + 2 + k].is_equal_approx(expected):
					failures += 1
					printerr("FAIL shadow detached from hub")
	var s = g.sand
	s.add(Vector2i.ZERO, -.017, .67, false)
	s.add(Vector2i(0, 26), -.185, .73, false)
	s.add(Vector2i(0, 26), .083, 0., false)
	s.add(Vector2i.LEFT, .06, 0., false)
	for field in g.fields:
		field.sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	for field in g.fields:
		check(field, Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
		check(field, Vector2i.LEFT, Vector2i(128, 0), -.017, .67)
		check(field, Vector2i.UP, Vector2i(0, 128), -.017, .67)
		check(field, -Vector2i.ONE, Vector2i(128, 128), -.017, .67)
		check(field, Vector2i.LEFT, Vector2i(127, 0), .06, 0.)
		check_floor(field, Vector2i.ZERO, Vector2i(0, 26), true)
		check_floor(field, Vector2i.LEFT, Vector2i(128, 26), true)
	s.dirty.clear()
	g.fields[0].sync(Vector3(Field.W * Field.Sand.SPAN, 0., 0.))
	await process_frame
	await RenderingServer.frame_post_draw
	var far = g.fields[0].distant
	checks += 1
	if far.deferred.has(Vector2i.ZERO) or far.occupied.get(far.slot(Vector2i.ZERO)) != Vector2i.ZERO:
		failures += 1
		printerr("FAIL deferred track absent when leaving the near atlas")
	checks += 1
	if not g.fields[1].distant.deferred.has(Vector2i.ZERO):
		failures += 1
		printerr("FAIL near cuts redundantly uploaded to the far atlas")
	for field in g.fields:
		check_art(field)
	check(g.fields[0], Vector2i(Field.W, 0), Vector2i.ZERO, 0., 0.)
	check(g.fields[1], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	check_floor(g.fields[0], Vector2i(Field.W, 0), Vector2i(0, 26), false)
	check_floor(g.fields[1], Vector2i.ZERO, Vector2i(0, 26), true)
	g.fields[0].sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	check(g.fields[0], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	check_floor(g.fields[0], Vector2i.ZERO, Vector2i(0, 26), true)
	# A guest launches and renders once before the partner exists. A partial
	# display transform must never survive that frame or the next one.
	g.garage()
	g.session.link.mine = g.session.profile(g)
	g.session.link.theirs = g.session.link.mine
	g.session.link.prepare_world(g.session.link.mine, 0, 0, 0)
	g.session.begin(g)
	var local: Vector3 = g.riders[0].p
	var other: Vector3 = g.session.remote.p
	g.session.prediction.shift[0] = Vector3(.2, 0., .03)
	g.update_scene(1. / 60.)
	checks += 1
	if not g.session.prediction.stored.is_empty() or local != g.riders[0].p or other != g.session.remote.p:
		failures += 1
		printerr("FAIL guest launch retained a visual correction in physics")
	g.garage()
	print("Terrain arrays: %d checks, %d failures" % [checks, failures])
	g.free()
	await create_timer(.3).timeout
	quit(1 if failures else 0)
