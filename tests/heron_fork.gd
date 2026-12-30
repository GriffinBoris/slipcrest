extends SceneTree
const Game = preload("res://src/main.tscn")
const Drive = preload("res://src/RideProbe.cs")
const GateRun = preload("res://src/gameplay/HeronRun.cs")
const Challenge = preload("res://src/gameplay/ChallengeSession.cs")
const DT := 1./120.
static var Kind = load("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
var profile:="res://build/heron-test-%d.cfg"%OS.get_process_id()
var checks:=0
var failed:=0

func _initialize():
	run.call_deferred()

func expect(ok: bool, message: String):
	checks+=1
	if not ok:
		failed+=1
		printerr("FAIL ",message)

func gate_rules():
	var f:=GateRun.new()
	var wet:Vector2=Kind.WashCenter + Vector2(-6,-34)
	var bank:Vector2=Kind.WashCenter + Vector2(-57,-34)
	var gap:=(wet+bank)*.5
	f.Reset(gap-Vector2.DOWN)
	expect(not f.Cross(gap+Vector2.DOWN,true,1.,DT) and f.Line==0,"gap between routes scores nothing")
	f.Cross(gap+Vector2.DOWN*2,true,1.,DT)
	expect(f.Missed,"missed gate asks the rider to return")
	expect(not f.Cross(wet+Vector2.DOWN,true,1.,DT),"teleport cannot create a gate")
	f.Reset(wet+Vector2.DOWN)
	expect(not f.Cross(wet-Vector2.DOWN,true,1.,DT),"backward crossing")
	expect(not f.Cross(wet+Vector2.DOWN,false,1.,DT),"crash through the posts")
	f.Reset(wet-Vector2.DOWN)
	expect(f.Cross(wet+Vector2.DOWN,true,1.,DT) and f.Next==1 and f.Line==1,
		"first gate chooses ford")
	expect(absf(f.LastPass-(1.-.5*DT))<1.e-6,"sub-tick timing")
	var other:Vector2=Kind.WashCenter + Vector2(-65,-2)
	f.Cross(other-Vector2.DOWN,true,2.,DT)
	expect(not f.Cross(other+Vector2.DOWN,true,2.,DT) and f.Next==1,"no switching after entry")
	f.Reset(bank-Vector2.DOWN)
	expect(f.Cross(bank+Vector2.DOWN,true,1.,DT) and f.Line==2,"bank entry")
	f.Cross(other-Vector2.DOWN,true,2.,DT)
	expect(f.Cross(other+Vector2.DOWN,true,2.,DT) and f.Next==2,"stay on bank")
	var point:=f.Recover(false,0.)
	expect(f.Next==2 and point.y<f.Target.y and point.distance_to(other)<2.,"recover before next gate")
	f.Recover(true,0.)
	expect(f.Next==0 and f.Line==0 and f.LastPass==0.,"restart clears route and time")

func room_rules():
	var positions:=[]
	for i in 10:
		var slot:float=GateRun.GridLane(i)
		for taken in positions:
			expect(absf(slot-taken)>=4.5,"grid lane spacing")
		positions.append(slot)
	var start:Vector2=Kind.WashCenter + Vector2(-29,-102)
	var goal:Vector2=Kind.WashCenter + Vector2(-42,121)
	var center:Vector2=Kind.WashCenter
	var roster:={1:0,2:1}
	var host:=Challenge.new()
	var peer:=Challenge.new()
	host.Owner=1
	host.Kind=Kind.RallyHeron
	host.Serial=247
	host.Start=start
	host.Goal=goal
	host.Phase=Kind.RallyOpen
	host.Playing=true
	var packet:PackedByteArray=host.Beacon(0,2.,0,1,0,false,Vector2.ZERO)
	expect(packet.size()==316,"no extra room traffic")
	peer.Receive(packet,1,roster,center + Vector2(5000,0),4092.,true)
	expect(peer.Owner==0,"out-of-bounds course rejected")
	peer.Receive(packet,1,roster,center,4092.,false)
	expect(peer.Owner==0,"reject flooded invitation in a dry room")
	peer.Receive(packet,1,roster,center,120.,true)
	expect(peer.Owner==0,"finish beyond district boundary")
	peer.Receive(packet,1,roster,center,4092.,true)
	expect(peer.Invitation and peer.Owner==1 and peer.Serial==247,"valid wash invitation")
	var off_course:=packet.duplicate()
	off_course.encode_u32(10,248)
	off_course.encode_float(25,start.x+3.)
	peer.Receive(off_course,1,roster,center,4092.,true)
	expect(not peer.Invitation and peer.Serial==247,"shifted start cannot replace round")
	var missing:=packet.slice(0,315)
	peer.Receive(missing,1,roster,center,4092.,true)
	expect(not peer.Invitation and peer.Serial==247,"incomplete invitation does not clear round")
	peer.Fork.Reset(Kind.WashCenter + Vector2(-6,-35))
	peer.Fork.Cross(Kind.WashCenter + Vector2(-6,-33),true,3.,DT)
	peer.Receive(packet,1,roster,center,4092.,true)
	expect(peer.Fork.Next==1 and peer.Fork.Line==1,"repeat beacon retains rider's own progress")
	peer.Advance(4.1,1,2,true,roster)
	expect(peer.LostOwner and peer.Closed,"lost organizer closes challenge")
	peer.Reset(false)
	expect(peer.Fork.Next==0 and peer.Fork.Line==0 and peer.Owner==0,"clearing removes prior progress")

func menu(g, id: String, cmd:="ok"):
	g.cursor=g.rows().find(id)
	expect(g.cursor>=0,"menu has "+id)
	if g.cursor>=0: g.press(-2,cmd)

func race(g, bank:=false):
	var wet:=[0,0]
	var ev=g.event
	for tick in 3000:
		var inputs:=[Drive.control(g.riders[0],bank,.9)]
		if g.active==2: inputs.append(Drive.control(g.riders[1],not bank,.9))
		g.advance(DT,inputs)
		for i in g.active:
			# A quick rider skims most of the ford without touching the bed.
			if g.riders[i].physics.Buoyed>0. and absf(g.riders[i].p.z-Kind.WashCenter.y)<90.: wet[i]+=1
		if ev.ended: break
	expect(ev.ended,"the race ended")
	for i in g.active:
		var r=ev.run[i]
		var dry:bool=bank if i==0 else not bank
		print("  ",r.Fork.Label," time %.3f, split %.3f, water %d ticks"%[r.finished,r.Fork.Split,wet[i]])
		expect(r.Fork.Line==(2 if dry else 1) and r.next==4,"four gates on selected line")
		expect(r.finished>r.Fork.Split and r.Fork.Split>4. and r.finished<22.,"timed exit and finish")
		expect(wet[i]==0 if dry else wet[i]>90,"physical route choice")
		expect(g.riders[i].crash_count==0,"clean finish")

func play():
	var g=Game.instantiate()
	g.demo=true
	g.store_path=profile
	g.event_profile=profile
	root.add_child(g)
	g.menu_pad=-2
	g.selection[0]=2
	g.selection[1]=4
	var ev=g.event
	menu(g,"Single Player")
	menu(g,"Heron Fork","next_tab")
	expect(g.activity==Kind.RideEventsHeron and g.value("Drop zone")=="Heron Wash","fixed drop from setup")
	menu(g,"Ride")
	expect(ev.kind==Kind.RideEventsHeron and g.inside_area(ev.origin) and ev.countdown>0.,"single-player grid")
	race(g)
	var key:String=ev.record_id
	var ghost:String=ev.ghost_path(profile)
	var best:float=ev.run[0].finished
	expect(ev.fresh_best and ev.run[0].Fork.LineBest and ev.last_score>0 and FileAccess.file_exists(ghost),
		"solo finish stores ghost and line best")
	expect(absf(ev.records[key]-best)<1.e-5 and ev.records.has(key+"-ford-split"),"split and best stored")
	g.press(-2,"reset")
	expect(ev.ghost_samples.size()>80 and ev.run[0].Fork.Next==0,"retry against ghost")
	for tick in 1500:
		g.advance(DT,[Drive.control(g.riders[0],false,.9)])
		if ev.run[0].next>=2: break
	# Getting up after a fall costs time. Only a recovery costs the ranking.
	var fell:Vector3=g.riders[0].p
	g.riders[0]._crash(Vector3.ZERO,Vector3.ZERO)
	g.press(-2,"reset")
	for tick in ceili(Kind.MachineThrowTime/DT)+1:
		g.advance(DT,[[0.,0.,0.,0.,0.,false]])
	expect(g.riders[0].disabled==0. and not ev.run[0].invalid and ev.run[0].next==2
		and g.riders[0].p.distance_to(fell)<30.,"getting up keeps the run and the place")
	g.recover(0)
	expect(ev.run[0].invalid and ev.run[0].next==2 and g.riders[0].p.z<ev.run[0].Fork.Target.y,"recover on gravel bar, unranked")
	for tick in 2000:
		g.advance(DT,[Drive.control(g.riders[0],false,.9)])
		if ev.ended: break
	expect(ev.ended and ev.run[0].finished>0. and not ev.fresh_best and absf(ev.records[key]-best)<1.e-5,
		"recovered finish keeps the ranked record")
	g.garage()
	g.sand.reseed(0)
	g.layout=1
	g.activity=Kind.RideEventsHeron
	menu(g,"Ride")
	g.press(-3,"ok")
	expect(g.active==2 and ev.kind==Kind.RideEventsHeron,"split grid")
	race(g)
	expect(ev.run[0].Fork.HasDelta and not ev.run[1].Fork.HasDelta,"compare against same line only")
	expect(ev.records.has(key+"-ford") and ev.records.has(key+"-bank") and ev.records.has(key+"-bank-split"),"independent route history")
	expect(ev.last_score==200,"both riders finish")
	var cfg:=ConfigFile.new()
	ev.store(cfg)
	var restored=preload("res://src/gameplay/RideEvents.cs").new()
	restored.restore(cfg)
	expect(restored.records==ev.records,"save round trip")
	restored.free()
	g.garage()
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ghost))

func descent(model: int, bank: bool, gas: float):
	var s=SandApi.Create(0)
	var m=MachineApi.Create(s,model)
	var f:=GateRun.new()
	m.spawn(Kind.WashCenter + Vector2(-29,-102))
	var wet:=0
	var last:=0.
	var gate_x:=PackedFloat32Array()
	for i in 3000:
		var c:Array=Drive.control(m,bank,gas)
		var throttle:float=gas if gas==1. else c[0]
		m.step(DT,0. if m.p.z>Kind.WashCenter.y+121. else throttle,0.,c[2],0.,0.,false)
		s.settle(DT)
		if f.Next==gate_x.size() and f.Next<4 and m.p.z>=f.Target.y: gate_x.append(m.p.x-Kind.WashCenter.x)
		if f.Cross(Vector2(m.p.x,m.p.z),m.disabled<=0.,(i+1)*DT,DT): last=f.LastPass
		for wheel in m.wheels:
			if wheel.contact and wheel.hit.y+wheel.sink<Kind.WashLevel and absf(wheel.hit.z-Kind.WashCenter.y)<90.:
				wet+=1
				break
		if m.p.z>=Kind.WashCenter.y+197. or m.disabled>0.: break
	var label:="model %d %s gas %.2f"%[model,"bank" if bank else "ford",gas]
	print("  %s gates %d, %.2f s, %d wet, exit %.1f m"%[label,f.Next,last,wet,m.p.z])
	expect(f.Next==4 and f.Line==(2 if bank else 1),label+" valid line "+str(gate_x))
	expect(wet==0 if bank else wet>90,label+" route surface")
	expect(m.crash_count==0 and m.p.z>=Kind.WashCenter.y+197. and m.v.is_finite(),label+" clean descent")

func run():
	gate_rules()
	room_rules()
	play()
	if "--stress" in OS.get_cmdline_user_args():
		for model in 6:
			for bank in [false,true]:
				for gas in [.86,.96,1.]:
					descent(model,bank,gas)
	else:
		descent(0,true,.96)
	print("Heron Fork: %d checks, %d failures"%[checks,failed])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failed else 0)
