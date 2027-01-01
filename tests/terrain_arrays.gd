extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

# Run with graphics to verify both views and all three texture arrays, including the
# borrowed samples on seams and reuse of a layer after a full window's travel.
const Game = preload("res://src/main.tscn")
const Field = preload("res://src/rendering/terrain/GroundMesh.cs")
var failures := 0
var checks := 0


func _initialize():
	run.call_deferred()


func check(field: Field, pos: Vector2i, point: Vector2i, cut: float, compaction: float):
	var i: int = field.tracks.Layer(pos, false)
	if i < 0:
		checks += 1
		if cut != 0. or compaction != 0.: failures += 1
		return
	var h = field.cuts.get_layer_data(i).get_pixelv(point).r
	var d = field.density.get_layer_data(i).get_pixelv(point).r
	checks += 1
	if absf(h - cut) > .000001 or absf(d - compaction) > .005:
		failures += 1
		printerr("FAIL ", pos, " ", point, " cut ", h, " compaction ", d)


func check_floor(field: Field, pos: Vector2i, point: Vector2i, present: bool):
	var layer: int = field.tracks.Layer(pos, false)
	var sample = field.substrate.get_layer_data(layer).get_pixelv(point) if layer >= 0 else Color.BLACK
	var floor_depth := .185 if present else 0.
	var pressure := .73 if present else 0.
	checks += 1
	if absf(sample.r - floor_depth) > .0002 or absf(sample.g - pressure) > .005:
		failures += 1
		printerr("FAIL substrate ", pos, " ", point, " ", sample)


func check_art(field: Field):
	for key in ["aggregate_map","relief_map"]:
		var layers: TextureLayered = field.material.get_shader_parameter(key)
		checks+=1
		if (not layers or layers.get_width()!=2048 or layers.get_height()!=2048
				or layers.get_layers()!=4 or not layers.has_mipmaps()
				or field.gravel.get_shader_parameter(key)!=layers
				or field.caster.material_override!=field.material):
			failures+=1
			printerr("FAIL missing or unshared ground layers ",key)
	for item in [["coast",1024,1024,12],["sprigs",1024,1024,10],["sprigs_form",1024,1024,10],["foliage",1024,1024,6],["foliage_form",1024,1024,6],
			["trees",512,512,72],["trees_form",512,512,72],["scrub",128,128,153],["scrub_form",128,128,153]]:
		var atlas:TextureLayered = load("res://assets/ground/%s.png"%item[0])
		checks += 1
		if (not atlas or atlas.get_width()!=item[1] or atlas.get_height()!=item[2]
				or atlas.get_layers()!=item[3] or not atlas.has_mipmaps()
				or (item[0]=="coast" and atlas!=field.material.get_shader_parameter("estuary_map"))):
			failures += 1
			printerr("FAIL coastal texture layers ",item[0]," ",[atlas.get_width(),atlas.get_height(),atlas.get_layers(),atlas.has_mipmaps()])
	var wind: Texture2D = field.material.get_shader_parameter("wind_forms")
	checks += 1
	if not wind or wind.get_width() != 1024 or wind.get_height() != 1024:
		failures += 1
		printerr("FAIL wind bed missing")
	for key in ["hollow_map", "clod_map"]:
		var lumps: Texture2D = field.material.get_shader_parameter(key)
		checks += 1
		if not lumps or lumps.get_width() != 1024 or not lumps.get_image().has_mipmaps() \
				or field.gravel.get_shader_parameter(key) != lumps:
			failures += 1
			printerr("FAIL relief missing, unfiltered or not shared with the stones ", key)
	for key in ["drift_map", "slide_map"]:
		var relief: Texture2D = field.material.get_shader_parameter(key)
		checks += 1
		if not relief or relief.get_width() != 1024 or not relief.get_image().has_mipmaps():
			failures += 1
			printerr("FAIL relief from afar missing or unfiltered ", key)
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
	var next = (spec.GroundMeshNearGrid + 1) * (spec.GroundMeshNearGrid + 1)
	if not is_equal_approx(points[next+1].x - points[next].x, spec.SandPitch * .5):
		failures += 1
		printerr("FAIL half pitch ring")
	for key in ["shoal_n","shoal_albedo","shoal_h","silt_n","silt_albedo","silt_h"]:
		var scan: Texture2D = field.material.get_shader_parameter(key)
		checks += 1
		if not scan or scan.get_width()!=2048 or scan.get_height()!=2048:
			failures += 1
			printerr("FAIL missing bed scan ",key)
	checks += 1
	if not is_equal_approx(points[1].x - points[0].x, spec.SandPitch * .25):
		failures += 1
		printerr("FAIL inner terrain spacing")
	var fine: Texture2D = field.material.get_shader_parameter("mineral_relief")
	checks += 1
	if not fine or fine.get_width() != 2048:
		failures += 1
		printerr("FAIL mineral data missing")
	checks += 1
	if field.grass.get_shader_parameter("cuts") != field.cuts or (
		field.grass.get_shader_parameter("density_grid") != field.density
	):
		failures += 1
		printerr("FAIL foliage has the wrong terrain window")
	checks += 1
	if field.drift.get_shader_parameter("flow") != field.model.wind_frame or (
		field.grass.get_shader_parameter("patch_center") != Vector2(field.position.x, field.position.z)
	):
		failures += 1
		printerr("FAIL foliage has stale wind or position")


# Run the production sampler across an entire row of the near and far
# windows. Simulate stale GPU data by filling unused layers with a real cut.
# The page lookup must reject every copy while keeping the two valid tracks.
func check_track_row(field: Field):
	var world = field.model
	var image = world.get_tile(Vector2i(-2, 3))
	image.fill(Color(-.17,0,0))
	world.get_tile(Vector2i(17,3)).fill(Color(-.17,0,0))
	field.sync(Vector3.ZERO)
	var bogus := Image.create(129,129,false,Image.FORMAT_RF)
	bogus.fill(Color(-.17,0,0))
	var far_bogus := Image.create(65,65,false,Image.FORMAT_RF)
	far_bogus.fill(Color(-.17,0,0))
	for x in range(-10,11):
		var layer = posmod(x,spec.GroundMeshW) + 3*spec.GroundMeshW
		if field.tracks.Unused(layer,false):
			field.cuts.update_layer(bogus,layer)
	for x in range(-14,14):
		var layer = posmod(x,spec.GroundMeshFarWidth) + spec.GroundMeshFarWidth
		if field.tracks.Unused(layer,true):
			field.tracks.Distant.update_layer(far_bogus,layer)
	var view := SubViewport.new()
	view.size = Vector2i(56,2)
	root.add_child(view)
	var probe := ColorRect.new()
	probe.size = view.size
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type canvas_item;
#include "res://shaders/surface.gdshaderinc"
void fragment(){
	vec2 at = vec2((floor(UV.x*56.)-27.5)*5.,17.5);
	COLOR = vec4(step(.001,abs(offset(at))),0.,0.,1.);
}"""
	for key in ["cuts","distant_cuts","cell_pitch","patch_count","distant_count",
			"track_layers","track_origin","patch_center"]:
		mat.set_shader_parameter(key,field.material.get_shader_parameter(key))
	probe.material = mat
	view.add_child(probe)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await process_frame
	await RenderingServer.frame_post_draw
	var result := view.get_texture().get_image()
	for x in range(-28,28):
		checks += 1
		var cut := result.get_pixel(x+28,0).r > .5
		if cut != (x in [-2,17]):
			failures += 1
			printerr("FAIL unexpected track row at ",x," cut ",cut)
	view.free()


# The shadow cache is per terrain view. Move one rider by a whole cell
# and compare world-aligned texels where the two surveys overlap.
func check_forest(fields):
	var point := Vector3(-400,30,-700)
	for field in fields:
		field.sync(point)
	await process_frame
	await RenderingServer.frame_post_draw
	var first:Texture2D=fields[0].material.get_shader_parameter("canopy")
	var second:Texture2D=fields[1].material.get_shader_parameter("canopy")
	checks += 1
	if first==null or second==null or first==second or first.get_size()!=Vector2(512,512):
		failures += 1
		printerr("FAIL missing per-camera canopy image")
		return
	var original:=first.get_image()
	var stable:Vector3 = fields[0].material.get_shader_parameter("canopy_window")
	fields[1].sync(point+Vector3.RIGHT*32.)
	await process_frame
	await RenderingServer.frame_post_draw
	var other:Vector3 = fields[1].material.get_shader_parameter("canopy_window")
	checks += 1
	if (other-stable!=Vector3(32,0,0) or stable!=fields[0].material.get_shader_parameter("canopy_window")
			or stable.z!=1./256. or first.get_image().get_data()!=original.get_data()):
		failures += 1
		printerr("FAIL canopy moved between split views")
	var current:=second.get_image()
	var covered:=0
	var mismatches:=0
	for y in range(0,512,7):
		for x in range(0,448,7):
			var pixel:=original.get_pixel(64+x,y)
			if pixel.r>.125 and pixel.g>.125: covered+=1
			if pixel!=current.get_pixel(x,y): mismatches+=1
	checks+=1
	if covered<120 or mismatches!=0:
		failures+=1
		printerr("FAIL canopy cover ",covered," seams ",mismatches)
	for field in fields:
		field.sync(Vector3(1720,60,100))
		checks+=1
		if field.material.get_shader_parameter("canopy_window")!=Vector3.ZERO:
			failures+=1
			printerr("FAIL canopy survived leaving the woods")


func run():
	if DisplayServer.get_name() == "headless":
		printerr("Run this test with a graphics device")
		quit(2)
		return
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	checks += 1
	if g.fields.size() != 1 or g.views[1].size != Vector2i(2, 2) or g.panels[1].visible:
		failures += 1
		printerr("FAIL solo allocated split terrain or render target")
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
	# A slow machine gets the leaner ground only once the full one has drawn in to its shape.
	var rings: Mesh = g.fields[0].mesh
	var share := 1.
	g.demo = false
	for i in 300:
		g.prefs.tick(g, .05)
		if g.fields[0].mesh != rings: break
		share = g.fields[0].material.get_shader_parameter("ring_share")
	g.demo = true
	checks += 1
	if g.fields[0].mesh == rings or share > .52 or g.fields[0].material.get_shader_parameter("ring_share") != 1.:
		failures += 1
		printerr("FAIL the ground changed its mesh at a share of ", share)
	g.prefs.scale = 1.
	g.prefs.cuts = 0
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
	g.fields[0].sync(Vector3.ZERO)
	var uploads: int = g.fields[0].tracks.Uploads
	g.fields[1].sync(Vector3.ZERO)
	checks += 1
	if (g.fields[0].cuts != g.fields[1].cuts or g.fields[0].tracks.Addresses == g.fields[1].tracks.Addresses
			or g.fields[1].tracks.Uploads != uploads):
		failures += 1
		printerr("FAIL split duplicates an upload or shares the camera page table")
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
	g.fields[0].sync(Vector3(spec.GroundMeshW * spec.SandSpan, 0., 0.))
	await process_frame
	await RenderingServer.frame_post_draw
	var far = g.fields[0].tracks
	checks += 1
	if far.Deferred(Vector2i.ZERO) or far.Layer(Vector2i.ZERO,true)<0:
		failures += 1
		printerr("FAIL deferred track absent when leaving the near atlas")
	checks += 1
	if not g.fields[1].tracks.Deferred(Vector2i.ZERO):
		failures += 1
		printerr("FAIL near cuts redundantly uploaded to the far atlas")
	for field in g.fields:
		check_art(field)
	check(g.fields[0], Vector2i(spec.GroundMeshW, 0), Vector2i.ZERO, 0., 0.)
	check(g.fields[1], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	check_floor(g.fields[0], Vector2i(spec.GroundMeshW, 0), Vector2i(0, 26), false)
	check_floor(g.fields[1], Vector2i.ZERO, Vector2i(0, 26), true)
	# These pages have identical wrapped coordinates but different world
	# addresses. Neither eye may overwrite the other's track.
	var remote := Vector2i(spec.GroundMeshW, 0)
	s.add(remote * spec.SandTile, -.081, .5, false)
	g.fields[0].sync(Vector3(spec.GroundMeshW * spec.SandSpan, 0., 0.))
	g.fields[1].sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	checks += 1
	if far.Layer(remote, false) == g.fields[1].tracks.Layer(Vector2i.ZERO, false):
		failures += 1
		printerr("FAIL distinct world pages occupy the same split-screen layer")
	check(g.fields[0], remote, Vector2i.ZERO, -.081, .5)
	check(g.fields[1], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	s.dirty.clear()
	g.fields[0].sync(Vector3.ZERO)
	await process_frame
	await RenderingServer.frame_post_draw
	check(g.fields[0], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	check_floor(g.fields[0], Vector2i.ZERO, Vector2i(0, 26), true)
	await check_track_row(g.fields[1])
	# Four seam neighbours per edit fill all 576 layers in a disjoint
	# window. The second camera must split its pool without disturbing P1.
	var middle = 4 * spec.GroundMeshW
	var edge = spec.GroundMeshW / 2
	for z in range(-edge + 1, edge, 2):
		for x in range(-edge + 1, edge, 2):
			s.add(Vector2i(middle + x, z) * spec.SandTile, -.123, .41, false)
	var made := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
	g.fields[1].sync(Vector3(middle * spec.SandSpan, 0., 0.))
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	checks += 1
	if Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) > made + 1e6:
		failures += 1
		printerr("FAIL parting riders make new track textures in the middle of the ride")
	checks += 1
	if g.fields[0].cuts == g.fields[1].cuts:
		failures += 1
		printerr("FAIL full independent windows still sharing physical layers")
	check(g.fields[1], Vector2i(middle + 1, 1), Vector2i.ZERO, -.123, .41)
	check(g.fields[0], Vector2i.ZERO, Vector2i.ZERO, -.017, .67)
	# A guest launches and renders once before the partner exists. A partial
	# display transform must never survive that frame or the next one.
	await check_forest(g.fields)
	var split_field: WeakRef = weakref(g.fields[1])
	g.garage()
	checks += 1
	if g.fields.size() != 1 or split_field.get_ref() or g.views[1].render_target_update_mode != SubViewport.UPDATE_DISABLED:
		failures += 1
		printerr("FAIL split terrain survived return to garage")
	g.session.link.mine = g.session.profile(g)
	g.session.link.theirs = g.session.link.mine
	g.session.link.prepare_world(g.session.link.mine, 0, 0)
	g.session.begin(g)
	var local: Vector3 = g.riders[0].p
	var other: Vector3 = g.session.remote.p
	g.session.prediction.timeline.LocalShift = Vector3(.2, 0., .03)
	g.update_scene(1. / 60.)
	checks += 1
	if g.session.prediction.timeline.Presented or local != g.riders[0].p or other != g.session.remote.p:
		failures += 1
		printerr("FAIL guest launch retained a visual correction in physics")
	g.garage()
	print("Terrain arrays: %d checks, %d failures" % [checks, failures])
	g.free()
	var gc=preload("res://tests/ManagedMetrics.cs").new()
	for i in 2:
		await process_frame
		gc.DrainFinalizers()
		await process_frame
	await create_timer(.3).timeout
	quit(1 if failures else 0)
