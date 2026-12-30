extends "res://tests/shared_ground.gd"

# Run one latency per process with -- 40, -- 120 or -- 250.
const Group = preload("res://src/network/RoomRide.cs")
static var Pose = load("res://src/network/FriendPose.cs")
const Motion = preload("res://src/simulation/multiplayer/RiderWorld.cs")
const END := 1440
const JOIN := 180
const STALL := 260
const START := Vector2(1330., -700.)
const IDLE := [0., 0., 0., 0., 0., false]
const CREEK := Vector2(1272., -548.)
const PHASE := [0, 552, 804, 1080, END]
const TAIL := 600

class Link:
	var rng := RandomNumberGenerator.new()
	var delay: int
	var loss: int
	var queue := {}
	var dropped := 0
	var continuous := false
	var stall := true
	var reordered := 0
	var latest := {}

	func _init(ms: int, percent: int, seed_value: int):
		delay = ms
		loss = percent
		rng.seed = seed_value

	func send(t: int, topic: String, data: PackedByteArray, number := 0):
		if (continuous or t < END) and rng.randi_range(0, 99) < loss:
			dropped += 1
			return
		var due := t + roundi((delay + rng.randi_range(-28, 28)) * .12)
		if stall and due >= STALL and due < STALL + 240:
			due = STALL + 240
		if due < latest.get(topic, 0):
			reordered += 1
		latest[topic] = due
		if not queue.has(due):
			queue[due] = []
		queue[due].append([topic, data, number])

class Errors:
	# In the dust of the storm that is under way during the ride.
	static var gale := Vector3.ZERO
	var position := PackedFloat64Array()
	var angle := PackedFloat64Array()
	var sand := PackedFloat64Array()
	var storm := PackedFloat64Array()
	var veil := PackedFloat64Array()
	var final := [0., 0., 0., 0., 0.]
	var lock_ms := PackedFloat64Array()

	func sample(body, copy, probe: Vector3, done: bool, pose_only:=false):
		var a = body.sand
		var b = copy.sand
		var values := [
			body.p.distance_to(copy.p),
			rad_to_deg(body.basis.get_rotation_quaternion().angle_to(copy.basis.get_rotation_quaternion())),
			1000.*absf(a.offset(probe.x,probe.z)-b.offset(probe.x,probe.z)),
			1000.*absf(480.*(a.storm_progress(a.clock)-b.storm_progress(b.clock)).x+(a.storm_progress(a.clock)-b.storm_progress(b.clock)).y/23.),
			absf(a.veil(gale)-b.veil(gale))
		]
		if done:
			for i in values.size():
				if pose_only and i==2: continue
				final[i] = maxf(final[i], values[i])
			return
		position.append(values[0])
		angle.append(values[1])
		sand.append(values[2])
		storm.append(values[3])
		veil.append(values[4])

	func stats(values: PackedFloat64Array) -> String:
		values.sort()
		return "%.5f/%.5f/%.5f" % [values[ceili(.5*values.size())-1],values[ceili(.95*values.size())-1],values[-1]]

	func report(label: String):
		print("  ",label," n=",position.size()," m ",stats(position)," deg ",stats(angle),
			" mm ",stats(sand)," ms ",stats(storm)," veil ",stats(veil)," end %.5f/%.5f/%.5f/%.5f/%.5f" % final)
		if lock_ms:
			print("  First clock lock ms ",stats(lock_ms))


func room(id: int, kind: int):
	var g = make_player(kind)
	g.session = Group.new()
	var link = g.session.room
	link.hosting = true
	link.you = id
	link.seats = {1:0, 2:1, 3:2}
	link.prepare_world(g.session.profile(g),0,5)
	g.session.begin(g)
	g.sand.clock = 145. if id != 3 else 0.
	g.sand.sample_air()
	return g


# Start each manoeuvre on a known patch. Exclude half a second after each
# placement so a change of test site never becomes a measured pose error.
func setup(m, phase: int):
	m.spawn(CREEK if phase == 3 else START)
	if phase == 1:
		m.p += Vector3.UP * 2.
		m.v = Vector3(0.,4.,13.)
	elif phase == 2:
		m.p += Vector3.UP * 1.5
		m.basis = m.basis.rotated(Vector3.BACK,1.1)
		m.spin = Vector3(0.,0.,6.)
		m.v = Vector3(13.,0.,0.)
	elif phase == 3:
		m.v = Vector3(0.,0.,16.)
		for w in m.wheels:
			w.speed = 16./w.radius


func drive(ms: int, loss: int, kind: int, pair: bool, errors: Errors, late_errors: Errors, pattern := 0):
	var a = make_player(kind) if pair else room(1,kind)
	var b = make_player(kind) if pair else room(2,kind)
	var late = null if pair else room(3,kind)
	if pair:
		a.session.link.hosting = true
		a.session.link.theirs = b.session.link.mine
		b.session.link.theirs = a.session.link.mine
		for g in [a,b]:
			g.session.begin(g)
			g.sand.clock = 145.
			g.sand.sample_air()
	var body = a.session.remote if pair else a.riders[0]
	var copy = b.riders[0] if pair else MachineApi.Create(b.sand,kind)
	var peers := [] if pair else [[b,copy,Motion.new(),errors,-1],[late,MachineApi.Create(late.sand,kind),Motion.new(),late_errors,-1]]
	var link := Link.new(ms,loss,pattern*7919+ms*1000+loss*10+kind)
	var replies := Link.new(ms,loss,pattern*7919+ms*2000+loss*10+kind)
	replies.continuous = true
	link.continuous = not pair
	var sender = a.session.link.soil
	var receiver = b.session.link.soil
	var pred = b.session.prediction
	var pair_a = a.session.pair(a) if pair else []
	var pair_b = b.session.pair(b) if pair else []
	var history := []
	var dust: Vector2 = a.sand.storm_point(151.,0.,250.)
	Errors.gale = Vector3(dust.x,0.,dust.y)
	var probe := Vector3.ZERO
	var cuts := []
	var phase := 0
	var retained := [Vector2.ZERO,Vector2.ZERO]
	var measured := [{},{}]
	var last_input := -100
	var controls := IDLE
	var ready := false
	var rolled := false
	var jumped := false
	var wet := false
	var peak := 0.
	var valid := true
	var tag := "%s %d %d%% model %d seed %d" % ["pair" if pair else "room",ms,loss,kind,pattern]
	var stop:=-1
	var deadline:=600 if ms==250 else 240
	for t in END + 1200 + 2*deadline:
		if t>=END+TAIL and (pair or (stop>=0 and t>stop+2*deadline)):
			break
		var now := roundi((t+1)*1000.*DT)
		if t in PHASE:
			phase = PHASE.find(t)
			setup(body,phase)
			if t == 0:
				copy.spawn(START)
			if not pair:
				a.session.epoch = phase
				# At parking, keep one observer at each site. Every saved
				# contact must be measured within the 120 m interest radius.
				for peer in peers:
					var creek:bool=phase==3 or (t==END and peer[0]==b)
					peer[0].riders[0].spawn((CREEK if creek else START)+Vector2(10.,0.))
		var input := DIG if t < 135 else GAS if t < 804 or (t >= 1080 and t < END) else IDLE
		if pair:
			if t < END + 120:
				pred.step(pair_b,input,true,ready)
			if t%3 == 0:
				link.send(t,"input",pred.append_history(RideStateApi.request(input,true,0,0,receiver)),t)
		if not pair and t == JOIN:
			for frame in history:
				frame[0] = 0
				late.session._frame(late,frame)
		for msg in replies.queue.get(t,[]):
			a.session._frame(a,msg[1])
		replies.queue.erase(t)
		for msg in link.queue.get(t,[]):
			var data: PackedByteArray = msg[1]
			match msg[0]:
				"input":
					if msg[2] > last_input:
						a.session._request(a,data,now)
						last_input = msg[2]
				"soil":
					valid = receiver.receive(msg[2],data) and valid
				"pose":
					if msg[2] > pred.host_tick:
						b.session._snapshot(b,data,now)
						ready = pred.host_tick == msg[2]
						valid = ready and valid
				"room","sky":
					for peer in peers:
						var g = peer[0]
						if g == late and msg[2] < JOIN:
							continue
						var first: bool = g == late and not g.session.rally.offset_ready
						g.session._frame(g,data)
						if first and g.session.rally.offset_ready:
							late_errors.lock_ms.append((t-JOIN)*DT*1000.)
						if msg[0] == "sky":
							continue
						var m = peer[1]
						var world = peer[2]
						var end: int = 18+Pose.byte_count(m)
						var old := Transform3D(m.basis,m.p)
						if not Pose.apply(m,data.slice(18,end),1.):
							valid = false
							continue
						m.disabled = data[13]/30.
						var continuous: bool = peer[4] == data[12] and old.origin.distance_to(m.p)<8.
						peer[4] = data[12]
						world.Receive(1,now,Transform3D(m.basis,m.p),continuous)
						if continuous:
							m.p = old.origin
							m.basis = old.basis
		link.queue.erase(t)
		if pair:
			var idle := t-last_input>36
			controls = a.session.prediction.consume(body,controls,idle)
			input = a.session.parked_input(body) if idle else controls
		if t < END:
			body.step(DT,input[0],input[1],0.,0.,0.,false)
			var w = body.wheels[-1]
			if w.contact:
				probe = w.hit
				if t%12==0:
					cuts.append(probe)
			rolled = rolled or (phase == 2 and body.basis.y.y < -.5)
			jumped = jumped or (phase == 1 and body.air > .32)
			wet = wet or (phase == 3 and body.physics.Buoyed > .001)
			peak = maxf(peak,a.sand.veil(Errors.gale))
		if pair:
			if t < END + 120:
				a.sand.finish(pair_a)
			if t%5 == 0:
				link.send(t,"pose",a.session.snapshot(a),a.sand.ticks)
			var retry: int = sender.channel.BeginSend(true,now)
			if retry:
				link.send(t,"soil",a.sand.history[retry],retry)
			if a.sand.batches > sender.sent:
				var n: int = sender.channel.Next(true)
				link.send(t,"soil",a.sand.history[n],n)
			valid = receiver.pump(b.sand,DT) and valid
			if t < END and t-PHASE[phase] >= 60:
				pred.present(pair_b)
				errors.sample(body,copy,probe,false)
				pred.restore(pair_b)
		else:
			a.sand.settle(DT)
			a.sand.wind_near(a.riders)
			if t>=END-1 and stop<0 and not a.sand.pending_slopes and not a.sand.slides and a.sand.in_flight.is_empty():
				stop=t
				# Keep this same cut fresh through both measurements. Otherwise
				# the storm starts a new edit on the distant first site at 20 s.
				for g in [a,b,late]:
					g.sand.resume_wind()
			if a.sand.collect():
				var frame := PackedByteArray([1,0])
				frame.append_array(a.session.frame(body))
				link.send(t,"room",frame,t)
				if t<JOIN:
					history.append(frame.duplicate())
			if t%29 == 0:
				link.send(t,"sky",PackedByteArray([1,0])+a.session.rally.packet(a),t)
			for peer in peers:
				var g = peer[0]
				if g == late and t < JOIN:
					continue
				var m = peer[1]
				var world = peer[2]
				var current := Transform3D(m.basis,m.p)
				world.Sync(1,current,m.v,m.spin,not m.grounded and m.disabled<=0.)
				world.Step(now,DT)
				var state: Transform3D = world.Pose(1,current)
				m.p = state.origin
				m.basis = state.basis
				g.sand.peer_count = 2
				g.sand.drain_contacts(g.riders[0].p)
				g.sand.settle(DT)
				g.sand.wind_near(g.riders)
				if g.sand.collect():
					var id: int = g.session.room.you
					var reply := PackedByteArray([id,0])
					reply.append_array(g.session.frame(g.riders[0]))
					replies.send(t,str(id),reply,t)
				# A slide can still be running several seconds after parking.
				# Measure parked motion at five seconds and ground from rest.
				if t==END+TAIL-1:
					peer[3].sample(body,peer[1],probe,true,true)
				if stop>=0 and (t==stop+deadline or t==stop+2*deadline):
					var index:=0 if t==stop+deadline else 1
					var eye:Vector3=g.riders[0].p
					for n in cuts.size():
						var p: Vector3 = cuts[n]
						if Vector2(p.x-eye.x,p.z-eye.z).length_squared()>120.*120.: continue
						measured[index][n]=true
						var error:=Vector2(absf(a.sand.offset(p.x,p.z)-g.sand.offset(p.x,p.z)),
							absf(a.sand.packed(p.x,p.z)-g.sand.packed(p.x,p.z)))
						retained[index]=retained[index].max(error)
						if index==0: peer[3].final[2]=maxf(peer[3].final[2],1000.*error.x)
				if t < END and t-PHASE[phase] >= 60 and world.Count and g.session.rally.offset_ready:
					peer[3].sample(body,m,probe,false)
	expect(rolled and jumped and wet and peak>.9 and cuts.size()>8,tag+" roll, jump, water, storm and ruts "+str([rolled,jumped,wet,peak,cuts.size()]))
	expect(valid and not a.sand.overflow and link.dropped and link.reordered,tag+" valid through loss and reordering")
	if pair:
		expect(receiver.played==a.sand.batches and matches(a.sand,b.sand),tag+" all terrain catches up "+str([receiver.played,a.sand.batches]))
		for p in cuts:
			errors.sample(body,copy,p,true)
	else:
		print("  ",tag," rest ",stop-END+1," residual ",retained[0]," twice ",retained[1]," tx ",a.sand.repair.Sent," pending ",a.sand.repair.Pending," rx ",b.sand.repair.Received," ",late.sand.repair.Received)
		expect(stop>=0 and stop<END+1200,tag+" sand stops")
		expect(measured[0].size()==cuts.size() and measured[1].size()==cuts.size(),tag+" every cut sampled in range at both deadlines")
		expect(agrees(retained[1]),tag+" retained height and packing by twice the deadline")
		for peer in peers:
			expect(peer[0].sand.backlog==0 and peer[0].session.rally.offset_ready,tag+" clock and queue")
		late.free()
	a.free()
	b.free()
	return retained


func agrees(error: Vector2) -> bool:
	return error.x<=.020 and error.y<=.1


func run():
	var args := OS.get_cmdline_user_args()
	var ms := 40 if args.is_empty() else int(args[0])
	for loss in [2,5]:
		var pair := Errors.new()
		var group := Errors.new()
		var late := Errors.new()
		for kind in 6:
			drive(ms,loss,kind,true,pair,late)
			var retained=drive(ms,loss,kind,false,group,late)
			expect(agrees(retained[0]),"model %d retained height and packing by deadline"%kind)
		for row in [["pair",pair],["room",group],["late",late]]:
			row[1].report("%s %d %d%%" % [row[0],ms,loss])
			expect(row[1].storm[-1]<50,row[0]+" shared clock stays within 50 ms after lock")
			var end: Array = row[1].final
			expect(end[0]<.005 and end[1]<.1 and end[3]<50 and end[2]<=20, row[0]+" parked pose and clock recover")
		expect(late.lock_ms.size()==6,"each late joiner locks to the leader")
	print("Sync link: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
