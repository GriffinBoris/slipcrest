extends SceneTree
# A driver churns the same patch for 220 ticks. Send actual encoded poses
# over a deterministic ordered link with one-way delay and optional stalls.
static var Pose = load("res://src/network/FriendPose.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Soil = preload("res://src/simulation/multiplayer/RoomSand.cs")
const DT := 1./120.
const DIG := 220
# A level pool of Fern River, a dune at The Blow, the mud of Heron Flats, the wet sand of Long
# Beach and the bed of Glass Lake.
const DRY := Vector2(1689.,288.)
const MUD := Vector2(-75.,-1110.)
const LAKE := Vector2(1272.,-548.)
static var Island = load("res://tests/IslandFixture.cs")
static var Rain = load("res://tests/RainFixture.cs")
var WET: Vector2 = Island.Pool(Vector2(-528.,-532.),.35,.4)
var STRAND: Vector2 = Island.Strand(60.,8.)
var TRACK: Vector3 = Rain.Muddiest()
var checks := 0
var failures := 0

func _initialize():
	run.call_deferred()

func expect(ok: bool, message: String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",message)

func mass(s) -> float:
	var total:float=s.tossed
	for tile in s.tiles.values():
		for height in tile.get_data().to_float32_array():
			total+=height
	return total*.0390625*.0390625

# In the rain the track goes from dry to mud while they dig. Each asks its own clock for it, and
# that of the guest is late.
func drive(label: String, start: Vector2, kind: int, delay: int, stalls: bool, rains := false):
	var host:=Soil.new()
	var guest:=Soil.new()
	for s in [host,guest]:
		s.monsoon=rains
		s.sky_offset=40. if rains else 0.
	host.authority=true
	guest.authority=true
	guest.peer_count=1
	var m=MachineApi.Create(host,kind)
	m.spawn(start)
	var packets:=[]
	var history:=[]
	var received:=0
	var sent:=0
	var p:Vector3
	var error:=0.
	var aligned:=0.
	var peak:=0.
	var backlog:=0
	var high_clearance:=0.
	var active:=0.
	var gap_at_release:=0.
	for step in 540:
		if step<DIG:
			m.step(DT,1.,1.,0.,0.,0.,false)
			# Wet clay lets the locked front wheels creep. Hold the machine,
			# so the depth of one patch can be compared.
			m.p=Vector3(start.x,m.p.y,start.y)
			m.v=Vector3(0.,m.v.y,0.)
			p=m.wheels[-1].hit
		host.settle(DT,88)
		if step<DIG and host.collect():
			var data:=PackedByteArray([1,0])
			var pose:PackedByteArray=Pose.encode(m)
			data.append_array(host.packet(PackedByteArray([m.kind,0,0,0,0,0,0,0,0,0]),pose,0,0.))
			var stall:=12 if stalls and step%72==23 else 0
			packets.append([step+delay+stall,data,18+pose.size(),m.p])
			sent+=data[14]+data[15]+data[16]+data[17]
		while packets and packets[0][0]<=step:
			var frame = packets.pop_front()
			guest.receive(frame[1],frame[2],frame[3])
		guest.drain_contacts(Vector3(start.x-8,0.,start.y))
		received+=guest.contacts.AppliedX().size()
		backlog=maxi(backlog,guest.backlog)
		guest.settle(DT,88)
		if step<DIG:
			var depth:float=host.offset(p.x,p.z)
			high_clearance=maxf(high_clearance,p.y-host.height(p.x,p.z))
			history.append([p,depth])
			var gap:=absf(depth-guest.offset(p.x,p.z))
			error+=gap
			peak=maxf(peak,gap)
			# The first tick of a four-tick packet is sent three ticks late.
			if step>=3+delay:
				var lag=history[step-3-delay]
				aligned+=absf(lag[1]-guest.offset(lag[0].x,lag[0].z))
		if step==DIG-1:
			active=host.offset(p.x,p.z)
			gap_at_release=absf(active-guest.offset(p.x,p.z))
			expect(absf(mass(host))<.000002 and absf(mass(guest))<.000002,label+" volume under power")
	var settled:float=host.offset(p.x,p.z)
	var settled_gap:=absf(settled-guest.offset(p.x,p.z))
	error/=DIG
	aligned/=DIG-3-delay
	print("  %s %d contacts, queue %d, mean/peak %.1f/%.1f mm, aligned %.2f mm, release %.1f mm, settled %.2f mm"%
		[label,sent,backlog,1000.*error,1000.*peak,1000.*aligned,1000.*gap_at_release,1000.*settled_gap])
	if kind==5 and start==WET:
		print("  Maximum clearance at truck tread %.1f mm"%(1000.*high_clearance))
		expect(high_clearance<.06,"truck cannot keep excavating below its tread")
	if start in [STRAND,LAKE]:
		expect(active<-.012 and active>-.2,label+" wet sand supports a shallow rut")
	else:
		expect(active<-.08 and settled<-.04,label+" meaningful cut remains")
	expect(not packets and sent>150 and received==sent and guest.backlog==0 and backlog<=4,label+" all cuts accounted for")
	expect(absf(mass(host))<.000002 and absf(mass(guest))<.000002,label+" settled volume")
	expect(error<(.065 if stalls else .045 if delay>1 else .025),label+" depth error under power")
	expect(aligned<(.055 if stalls else .003),label+" matched simulation time")
	expect(settled_gap<(.015 if stalls else .008),label+" convergence after clearing the spot")

func frame(id: int, empty: bool) -> PackedByteArray:
	var data:=PackedByteArray()
	var count:=0
	data.resize(18+16*30)
	data.encode_u16(0,id)
	for slot in 4:
		if empty and slot in [0,2]:
			continue
		data[14+slot]=4
		for wheel in 4:
			var at:=18+count*30
			data.encode_float(at,id*10.+slot+wheel*.125)
			data[at+12]=96
			data[at+13]=120
			count+=1
	data.resize(18+count*30)
	return data

func cadence():
	var s:=Soil.new()
	s.peer_count=3
	for rider in range(1,4):
		s.receive(frame(rider,rider==2),18,Vector3(rider*10.,0.,0.))
	for slot in 4:
		s.drain_contacts(Vector3.ZERO)
		var observed:=Array(s.contacts.AppliedX())
		var expected:=[]
		for rider in range(1,4):
			if rider==2 and slot%2==0: continue
			for wheel in 4:
				expected.append(rider*10.+slot+wheel*.125)
		expect(observed==expected,"one ordered step per live rider, slot "+str(slot))
	expect(s.backlog==0,"no extra settling delay")
	s.receive(frame(1,false),18,Vector3(10.,0.,0.))
	s.drain_contacts(Vector3.ZERO)
	s.peer_count=9
	s.drain_contacts(Vector3.ZERO)
	expect(s.contacts.AppliedX().size()==12 and s.contacts.AppliedX()[0]==11. and s.backlog==0,
		"roster growth resumes at next unplayed contact")
	s.peer_count=1
	s.receive(frame(0,false),18,Vector3.ZERO)
	s.drain_contacts(Vector3.ZERO)
	expect(s.contacts.AppliedX().size()==12,"fast forward late join history")
	s.clear_remote()
	s.drain_contacts(Vector3.ZERO)
	expect(s.contacts.AppliedX().is_empty() and s.backlog==0,"rejoin drops stale contacts")

func run():
	cadence()
	drive("UTV",WET,4,1,false)
	drive("UTV 67 ms",WET,4,8,false)
	drive("UTV stalls",WET,4,2,true)
	drive("rail",WET,2,1,false)
	drive("dry",DRY,4,1,false)
	drive("truck",WET,5,1,false)
	drive("mud",MUD,4,2,true)
	drive("packed strand",STRAND,4,2,true)
	drive("lake bed",LAKE,2,1,false)
	drive("track in the rain",Vector2(TRACK.x,TRACK.y),4,2,true,true)
	drive("the same 67 ms",Vector2(TRACK.x,TRACK.y),5,8,false,true)
	if "--stress" in OS.get_cmdline_user_args():
		for vehicle in [1,3,5]:
			drive("wet model %d stalls"%vehicle,WET,vehicle,2,true)
			drive("wet model %d 67 ms"%vehicle,WET,vehicle,8,false)
		for vehicle in [2,5]:
			drive("mud model %d"%vehicle,MUD,vehicle,2,true)
			drive("packed strand model %d"%vehicle,STRAND,vehicle,2,true)
	print("Ford sync: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
