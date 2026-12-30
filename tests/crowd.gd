extends SceneTree

static var FriendPoseApi = load("res://src/network/FriendPose.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Ten vehicles cutting into one district. Time the client only, including
# receipt of nine simulated peers. Does not measure any GPU work.

const Group = preload("res://src/network/RoomRide.cs")
const Game = preload("res://src/main.tscn")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Soil = preload("res://src/simulation/multiplayer/RoomSand.cs")
const DT := 1./120.


func _initialize():
	run.call_deferred()


func launch(m: Machine):
	m.v.z=35.
	m.gear=4
	for wheel in m.wheels:
		wheel.speed=m.v.z/wheel.radius


func run():
	var sustained := "--sustain" in OS.get_cmdline_user_args()
	var slides := sustained or "--drift" in OS.get_cmdline_user_args()
	var steps:=720 if sustained else 250
	var waiting: Array[PackedByteArray]=[]
	var burst := 0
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
	if slides:launch(local)
	var others=[]
	var sessions=[]
	for j in 9:
		var kind: int = [5,2,1,3,0,4,5,0,1][j]
		var terrain=Soil.new()
		terrain.authority=true
		var m = MachineApi.Create(terrain,kind)
		m.spawn(g.session.origin + Vector2(((j+1)%5-2)*6.,-((j+1)/5)*8.))
		if slides:launch(m)
		others.append(m)
		var session = Group.new()
		session.ground=terrain
		session.room.mine=PackedByteArray([kind,0,0,0,0,0,0,0,0,0])
		session.room.you=j+2
		session.room.seats=room.seats
		sessions.append(session)
	var peak:=0
	var peak_backlog:=0
	var peak_packets:=0
	var n := 0
	var durations: Array[int]=[]
	var packets:=0
	for step in steps:
		var frames: Array[PackedByteArray]=[]
		for j in others.size():
			var m=others[j]
			if slides:
				m.step(DT,1.,0.,1. if step>=18 else 0.,0.,0.,step>=18)
			else:
				m.step(DT,.91,.94 if step<70 else 0.,.13,0.,0.,false)
			m.sand.settle(DT)
			if m.sand.collect():
				var data:=PackedByteArray([j+2,0])
				data.append_array(sessions[j].frame(m))
				frames.append(data)
		# Deliver a short network stall in order, followed by a burst.
		if slides and step>=80 and step<92:
			waiting.append_array(frames)
			frames.clear()
		elif waiting:
			frames=waiting+frames
			waiting=[]
			burst=frames.size()
		var t:=Time.get_ticks_usec()
		for frame in frames:
			g.session._frame(g,frame)
			packets+=1
		if slides:
			g.advance(DT,[[1.,0.,1. if step>=18 else 0.,0.,0.,step>=18]])
		else:
			g.advance(DT,[[1.,.96 if step<70 else 0.,.13,0.,0.,false]])
		durations.append(Time.get_ticks_usec()-t)
		peak=maxi(peak,g.sand.pending_slopes)
		peak_backlog=maxi(peak_backlog,g.sand.backlog)
		peak_packets=maxi(peak_packets,g.sand.in_flight.size())
		if local.v.is_finite() and local.p.is_finite():
			n+=1
	durations.sort()
	var median:=durations[steps/2]*.001
	var p95:=durations[ceili(steps*.95)-1]*.001
	var p99:=durations[ceili(steps*.99)-1]*.001
	print("Valid ticks ",n,"  remote seats ",g.session.peers.size(),"  frames ",packets,"  peak queue ", peak_backlog, "  final queue ",g.sand.backlog,"  peak in flight ",peak_packets,"  avalanches ",peak,"  p50/p95 ms ",median," ",p95)
	var final_queue: int=g.sand.backlog
	var seats: int=g.session.peers.size()
	var bank_passes: int=g.sand.contacts.BankPasses
	var thinned: int=g.sand.contacts.Thinned
	var first: int=g.sand.contacts.Prioritized
	for i in 120:
		g.sand.drain_contacts(local.p)
	var empty: bool=g.sand.backlog == 0
	var settle_ticks:=0
	var settled:=true
	if sustained:
		# No new inputs. Require the full queue to finish, including wind
		# and slides triggered by the final packets.
		for j in 3600:
			g.sand.drain_contacts(local.p)
			g.sand.settle(DT)
			settle_ticks+=1
			settled=g.sand.pending_slopes == 0 and g.sand.in_flight.is_empty() and not g.sand.slides
			if settled:
				break
	print("CROWD ",JSON.stringify({"peak":peak_backlog,"tail":final_queue,"burst":burst,"first":first,
		"bank_passes":bank_passes,"thinned":thinned,"p50_ms":median,"p95_ms":p95,"p99_ms":p99,
		"settle_ticks":settle_ticks,"peak_slopes":peak,"peak_parcels":peak_packets,"max_ms":durations[-1]*.001,"seats":seats,"packets":packets}))
	g.garage()
	g.free()
	var limit := OS.get_environment("SLIPCREST_P95_MS").to_float()
	var valid := n==steps and packets==9*(steps/4) and seats==9 and empty and settled and peak_backlog<29+burst
	if slides:
		valid=valid and burst==27 and first>0 and thinned>0 and bank_passes>0 and final_queue<29
	quit(0 if valid and (limit<=0. or p95<=limit) else 1)
