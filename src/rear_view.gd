extends RefCounted
# The rear camera reuses the terrain and the near-field vehicle layers.
# Request a frame only while the cockpit display is actually visible.
var view: SubViewport
var camera: Camera3D
var wait := 0.


func reset():
	if is_instance_valid(view):
		view.queue_free()
	view = null
	camera = null
	wait = 0.


func sync(g, dt: float, watching: bool):
	var m = g.riders[0]
	if (not g.prefs.values[9] or g.active!=1 or watching or not m.caged() or
			g.cameras[0].mode!=2 or g.look_inputs[0][1] or m.disabled>0. or not g.hud):
		if view:
			reset()
		return
	wait -= dt
	if wait>0.:
		return
	wait = .05
	if not view:
		view = SubViewport.new()
		view.size = Vector2i(432,126)
		view.world_3d = g.views[0].world_3d
		g.add_child(view)
		camera = Camera3D.new()
		camera.cull_mask = 1 | 2 | 8 | 16
		camera.far = 270.
		camera.fov = 34.
		view.mesh_lod_threshold = 3.
		view.add_child(camera)
		camera.current = true
	camera.global_transform = Transform3D(m.basis,m.p + m.basis * Vector3(0.,.91,-2.67))
	camera.rotate_object_local(Vector3.RIGHT,-.11)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE


func draw(ui, size: Vector2):
	if not view:
		return
	var m = ui.game.riders[0]
	var y := 136. if ui.game.session.playing else 18.
	var x := size.x*.5 - 147.
	ui.box(x-6.,y-5.,306.,96.,ui.INK)
	ui.draw_texture_rect(view.get_texture(),Rect2(x,y,-294.,86.),false)
	ui.box(x,y+86.,294.*clampf(m.rpm/10250.,0.,1.),4.,ui.YELLOW if m.rpm>9000. else ui.CYAN)
	ui.txt(Vector2(x+285.,y+76.),"G%d   %04d RPM" % [m.gear,roundi(m.rpm)],17,ui.PAPER,ui.DISPLAY,2,3)
