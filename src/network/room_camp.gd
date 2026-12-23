extends RefCounted

# Explicit private-room checkpoints, separate from offline trails. A new
# code opens the same world. Old codes never become permanent credentials.
const Trails = preload("res://src/storage/trails.gd")
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Link = preload("res://src/network/friend_link.gd")
const SIZE := 450
const CHUNK := 394
const LIMIT := 8
const CODEC := 0xD2
const SHALLOW := 2.8
# The upper bit of the chunk number selects half-float heights. Older
# readers reject that number as out of range instead of decoding a bad bed.
const WIDE := 0x80
const MAX_OFFSET := 2. * preload("res://src/network/friend_pose.gd").ALTITUDE_LIMIT
var outgoing := {}
var assembling := {}
var sweep := 0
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
		saved[key] = [ground.encoded_patch(key),ground.patch_bytes(key)]
	for key in ground.archived:
		saved[key] = [ground.archived[key],ground.patch_bytes(key)]
	return true


# Use the existing short, unretained room beacon. Quantize signed height
# with a square-root curve for fine tracks and keep tire compaction. Sparse
# patches often fit at 128x128. Bound the cost of dense, churned ground.
static func encode(layers: Array) -> Array:
	for side: int in [128,64,32,24]:
		var heights: Image = layers[0]
		var density: Image = layers[1]
		if side != Sand.TILE:
			heights = heights.duplicate()
			density = density.duplicate()
			heights.resize(side,side,Image.INTERPOLATE_BILINEAR)
			density.resize(side,side,Image.INTERPOLATE_BILINEAR)
		var cells := side*side
		var high := heights.get_data().to_float32_array()
		var wide := false
		for h in high:
			if absf(h) > SHALLOW:
				wide = true
				break
		# Preserve small ripples next to a deep trench without enlarging
		# regular track packets or changing the on-disk save.
		var raw := PackedByteArray()
		var start := cells * (2 if wide else 1)
		raw.resize(start + cells)
		var pack := density.get_data()
		for i in cells:
			var h := high[i]
			if wide:
				raw.encode_half(i*2, h)
			else:
				raw.encode_s8(i, roundi(signf(h) * sqrt(absf(h) / SHALLOW) * 127.))
			raw[start+i] = pack[i] & 0xf0
		var data := raw.compress(FileAccess.COMPRESSION_ZSTD)
		if data.size() <= CHUNK*LIMIT:
			return [side, data, WIDE if wide else 0]
	return []


func forget(id: int):
	outgoing.erase(id)
	delivered.erase(id)


func extend(session, out: PackedByteArray):
	if not reopen or not saved or not session.peers:
		return
	var peers: Array = session.peers.keys()
	var id: int = peers[index % peers.size()]
	index += 1
	if not delivered.has(id):
		delivered[id] = {}
		outgoing.erase(id)
	var sent: Dictionary = delivered[id]
	if not outgoing.has(id):
		var at: Vector3 = session.peers[id].model.p
		var center := Vector2i(floori(at.x/Sand.SPAN),floori(at.z/Sand.SPAN))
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
		var source: Array = saved[key]
		var layers: Array = Sand.images(source[0].decompress(source[1],FileAccess.COMPRESSION_ZSTD))
		sent[key] = true
		if layers.is_empty():
			return
		var encoded := encode(layers)
		if encoded.is_empty():
			return
		sweep = (sweep+1) & 255
		outgoing[id] = [key,encoded[0],encoded[1],0,sweep,encoded[2]]
	var tx: Array = outgoing[id]
	var data: PackedByteArray = tx[2]
	var n: int = tx[3]
	out.resize(SIZE)
	out.encode_u16(42,id)
	out.encode_s16(44,tx[0].x)
	out.encode_s16(46,tx[0].y)
	out[49] = CODEC
	out[50] = tx[1]
	out[51] = n | tx[5]
	out.encode_u16(52,data.size())
	out[54] = tx[4]
	for j in mini(CHUNK,data.size()-n*CHUNK):
		out[56+j] = data[n*CHUNK+j]
	tx[3] += 1
	if tx[3]*CHUNK >= data.size():
		outgoing.erase(id)


func receive(g, id: int, packet: PackedByteArray):
	var room = g.session.room
	if packet.size()!=SIZE or id!=1 or room.listed or packet.decode_u16(42)!=room.you or packet[49]!=CODEC:
		return
	var key := Vector2i(packet.decode_s16(44),packet.decode_s16(46))
	var terrain = g.sand
	var point := (Vector2(key)+Vector2(.5,.5))*Sand.SPAN
	var m = g.riders[0]
	if point.distance_to(Vector2(m.p.x,m.p.z))>64. or not g.inside_area(point):
		return
	if terrain.tiles.has(key) or terrain.archived.has(key) or saved.has(key):
		return
	var side := packet[50]
	var wide := (packet[51] & WIDE) != 0
	var n := packet[51] & ~WIDE
	var count := packet.decode_u16(52)
	if side not in [128,64,32,24] or count<1 or count>CHUNK*LIMIT or n*CHUNK>=count:
		return
	if n==0:
		assembling = {"key":key,"seq":packet[54],"side":side,"wide":wide,"length":count,"bytes":PackedByteArray()}
	if not assembling or assembling.key!=key or assembling.seq!=packet[54] or assembling.side!=side or assembling.length!=count:
		return
	var bytes: PackedByteArray = assembling.bytes
	if assembling.wide != wide or bytes.size()!=n*CHUNK:
		return
	bytes.append_array(packet.slice(56,56+mini(CHUNK,count-bytes.size())))
	if bytes.size()!=count:
		return
	assembling.clear()
	var cells := side*side
	var start := cells * (2 if wide else 1)
	var raw := bytes.decompress(start + cells,FileAccess.COMPRESSION_ZSTD)
	if raw.size()!=start + cells:
		return
	var patch := Image.create(side,side,false,Image.FORMAT_RF)
	var density := Image.create_from_data(side,side,false,Image.FORMAT_R8,raw.slice(start))
	for i in cells:
		var h: float
		if wide:
			h = raw.decode_half(i*2)
			if not is_finite(h) or absf(h) > MAX_OFFSET:
				return
		else:
			var q := clampf(raw.decode_s8(i)/127.,-1.,1.)
			h = q * absf(q) * SHALLOW
		patch.set_pixel(i%side,i/side,Color(h,0.,0.))
	if side < Sand.TILE:
		patch.resize(Sand.TILE,Sand.TILE,Image.INTERPOLATE_BILINEAR)
		density.resize(Sand.TILE,Sand.TILE,Image.INTERPOLATE_BILINEAR)
	terrain.get_tile(key).copy_from(patch)
	terrain.packing[key].copy_from(density)
	saved[key] = true
