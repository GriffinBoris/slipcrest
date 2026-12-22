extends RefCounted

# Explicit private-room checkpoints, separate from offline trails. A new
# code opens the same world. Old codes never become permanent credentials.
const Trails = preload("res://src/trails.gd")
const Sand = preload("res://src/sand.gd")
const Link = preload("res://src/friend_link.gd")
const OFFSET := 50
const SIZE := 450
const GRID := 20
var profile := ""
var reopen := false
var saved := {}
var delivered := {}
var index := 0
var anchor := Vector2.ZERO
var heading := 0.


static func location(g) -> String:
	return g.store_path.get_basename() + "-camp.cfg"


static func read_world(g) -> PackedByteArray:
	var meta := ConfigFile.new()
	if meta.load(location(g)) != OK:
		return PackedByteArray()
	var raw = meta.get_value("camp","world",null)
	if not raw is PackedByteArray or not Link.valid_world(raw):
		return PackedByteArray()
	if not FileAccess.file_exists(Trails.new(location(g)).path_for(raw.decode_u32(0))):
		return PackedByteArray()
	return raw


func save(g) -> bool:
	var s = g.session
	if s.room.listed or s.room.you != 1 or not s.playing:
		return false
	var m = g.riders[0]
	var spot := Vector2(m.p.x,m.p.z)
	if not g.inside_area(spot):
		return false
	var path := location(g)
	var store := Trails.new(path)
	if not store.save(s.ground,[[spot,atan2(m.basis.z.x,m.basis.z.z)]]):
		return false
	var meta := ConfigFile.new()
	meta.set_value("camp","world",s.room.world)
	return meta.save(path) == OK


func restore(ground) -> bool:
	var store := Trails.new(profile)
	if not store.restore(ground) or store.marks.size() != 1:
		return false
	anchor = store.marks[0][0]
	heading = store.marks[0][1]
	for key in ground.tiles:
		saved[key] = true
	for key in ground.archived:
		saved[key] = true
	return true


# The relay never retains a non-vehicle frame up to 460 bytes. Use spare
# space on the existing challenge beacon. A rider in range receives a
# low-pass version of a saved patch once. Live tire sweeps take priority.
func extend(session, out: PackedByteArray):
	if not reopen or not saved or not session.peers:
		return
	var peers: Array = session.peers.keys()
	var id: int = peers[index % peers.size()]
	index += 1
	var at: Vector3 = session.peers[id].model.p
	var center := Vector2i(floori(at.x/Sand.SPAN),floori(at.z/Sand.SPAN))
	if not delivered.has(id):
		delivered[id] = {}
	var sent: Dictionary = delivered[id]
	var best := 101
	var key := center
	for z in range(-10,11):
		for x in range(-10,11):
			var dist := x*x+z*z
			if dist >= best:
				continue
			var candidate := center + Vector2i(x,z)
			if saved.has(candidate) and not sent.has(candidate):
				key = candidate
				best = dist
	if best == 101:
		return
	sent[key] = true
	var layers: Array = session.ground.read_patch(key)
	if layers.is_empty():
		return
	var reduced: Image = layers[0].duplicate()
	reduced.generate_mipmaps()
	reduced.resize(GRID,GRID,Image.INTERPOLATE_TRILINEAR)
	out.resize(SIZE)
	out.encode_u16(42,id)
	out.encode_s16(44,key.x)
	out.encode_s16(46,key.y)
	for y in GRID:
		for x in GRID:
			var h := reduced.get_pixel(x,y).r
			var code := signf(h)*sqrt(minf(1.,absf(h)/1.8))
			out.encode_s8(OFFSET+y*GRID+x,roundi(code*127.))


func receive(g, id: int, packet: PackedByteArray):
	var room = g.session.room
	if packet.size()!=SIZE or id!=1 or room.listed or packet.decode_u16(42)!=room.you:
		return
	var key := Vector2i(packet.decode_s16(44),packet.decode_s16(46))
	var terrain = g.sand
	var point := (Vector2(key)+Vector2(.5,.5))*Sand.SPAN
	var m = g.riders[0]
	if point.distance_to(Vector2(m.p.x,m.p.z))>64. or not g.inside_area(point):
		return
	if terrain.tiles.has(key) or terrain.archived.has(key) or saved.has(key):
		return
	var patch := Image.create(GRID,GRID,false,Image.FORMAT_RF)
	for y in GRID:
		for x in GRID:
			var q := clampf(packet.decode_s8(OFFSET+y*GRID+x)/127.,-1.,1.)
			patch.set_pixel(x,y,Color(q*absf(q)*1.8,0.,0.))
	patch.resize(Sand.TILE,Sand.TILE,Image.INTERPOLATE_BILINEAR)
	terrain.get_tile(key).copy_from(patch)
	saved[key] = true
