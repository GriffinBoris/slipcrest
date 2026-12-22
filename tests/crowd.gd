extends SceneTree
# Ten vehicles cutting into one district. Time the client only, including
# receipt of nine simulated peers. Does not measure any GPU work.

const Group = preload("res://src/room_ride.gd")
const Game = preload("res://src/main.tscn")
const Machine = preload("res://src/machine.gd")
const Soil = preload("res://src/room_sand.gd")
const DT := 1./120.


func _initialize():
	run.call_deferred()


func run():
	var g = Game.instantiate()
	g.demo=true
	root.add_child(g)
	g.selection[0]=4
	g.menu_pad=-2
	g.session = Group.new()
	var room=g.session.room
	room.hosting=true
	room._notice('{"you":1,"world":"000000000d00","code":"0050","name":"Quiet Valley","public":false}')
	room._notice('{"roster":[[1,0],[2,1],[3,2],[4,3],[5,4],[6,5],[7,6],[8,7],[9,8],[10,9]]}')
	g.session.tick(g)
	var local=g.riders[0]
	var others=[]
	for j in 9:
		var kind: int = [5,2,1,3,0,4,5,0,1][j]
		var terrain=Soil.new()
		terrain.authority=true
		var m = Machine.new(terrain,kind)
		m.spawn(g.session.origin + Vector2(((j+1)%5-2)*6.,-((j+1)/5)*8.))
		others.append(m)
	var peak:=0
	var peak_backlog:=0
	var peak_packets:=0
	var n := 0
	var durations: Array[int]=[]
	var packets:=0
	for step in 250:
		var frames: Array[PackedByteArray]=[]
		for j in others.size():
			var m=others[j]
			m.step(DT,.91,.94 if step<70 else 0.,.13,0.,0.,false)
			m.sand.settle(DT)
			if m.sand.collect():
				var data:=PackedByteArray([j+2,0])
				var build:=PackedByteArray([m.kind,0,0,0,0,0,0,0,0,0])
				data.append_array(m.sand.packet(build,Group.Pose.encode(m),0,0.))
				frames.append(data)
		var t:=Time.get_ticks_usec()
		for frame in frames:
			g.session._frame(g,frame)
			packets+=1
		g.advance(DT,[[1.,.96 if step<70 else 0.,.13,0.,0.,false]])
		durations.append(Time.get_ticks_usec()-t)
		peak=maxi(peak,g.sand.avalanches.size())
		peak_backlog=maxi(peak_backlog,g.sand.strokes.size())
		peak_packets=maxi(peak_packets,g.sand.in_flight.size())
		if local.v.is_finite() and local.p.is_finite():
			n+=1
	durations.sort()
	print("Valid ticks ",n,"  remote seats ",g.session.peers.size(),"  frames ",packets,"  peak queue ", peak_backlog, "  final queue ",g.sand.strokes.size(),"  peak in flight ",peak_packets,"  avalanches ",peak,"  p50/p95 ms ",durations[125]*.001," ",durations[237]*.001)
	g.garage()
	g.free()
	var limit := OS.get_environment("SLIPCREST_P95_MS").to_float()
	var valid := n==250 and packets==558 and peak_backlog<29
	quit(0 if valid and (limit<=0. or durations[237]*.001<=limit) else 1)
