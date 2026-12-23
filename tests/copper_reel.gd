extends SceneTree
var d
func _initialize():
	root.unfocusable=true
	run.call_deferred()
func key(k:int,is_down:=true):
	var e:=InputEventKey.new()
	e.keycode=k
	e.physical_keycode=k
	e.pressed=is_down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func tap(k:int):
	key(k)
	key(k,false)
func run():
	d=load('res://src/dune_light.tscn').instantiate()
	root.add_child(d)
	tap(KEY_ENTER)
	for n in 16:await RenderingServer.frame_post_draw
	var scored:=0.
	var tagged:=0
	for n in 570:
		match n:
			0:tap(KEY_M)
			45:tap(KEY_T)
			73:tap(KEY_LEFT)
			92:tap(KEY_DOWN)
			99:tap(KEY_RIGHT)
			106:tap(KEY_DOWN)
			112:tap(KEY_RIGHT)
			136:tap(KEY_UP);tap(KEY_UP);tap(KEY_RIGHT)
			152:tap(KEY_P)
			185:tap(KEY_ENTER);key(KEY_W)
			354:
				key(KEY_W,false)
				scored=d.play.style.score
				print('Park gates ',d.route.passed,' style ',scored,' air ',d.g.riders[0].best_air)
				tap(KEY_P)
				for i in 5:tap(KEY_DOWN)
			385:tap(KEY_ENTER);key(KEY_W)
			514:key(KEY_W,false)
		if n>386 and n<514:
			var m=d.g.riders[0]
			var q:Vector2=d.route.truck_pos-Vector2(m.p.x,m.p.z)
			# Take a wide cut across the truck's path on the loose flat.
			var cut:Vector2=q+d.route.truck_dir*d.route.truck_speed*10.*clampf(q.length()/maxf(8.,m.v.length()),.25,1.)
			var angle:=Vector2(m.basis.z.x,m.basis.z.z).angle_to(cut)
			var turn:=0
			if d.play.stats.Chasing and absf(angle)>.07:turn=1 if angle>0. else -1
			key(KEY_D,turn>0)
			key(KEY_A,turn<0)
			if n%10==0:print("Tag ",n," gap ",q.length()," bearing ",angle," swaps ",d.play.stats.Tags)
		if n>386:tagged=maxi(d.play.stats.Tags,tagged)
		await RenderingServer.frame_post_draw
	print("GAMES REEL ",scored," pts, ",tagged," tag switches")
	d.ending=true
	d.other_motor.stop()
	d.g.garage()
	await create_timer(.39).timeout
	d.free()
	await create_timer(.26).timeout
	quit(0 if scored>0. and tagged>0 else 1)
