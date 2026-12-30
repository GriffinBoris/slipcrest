extends "res://tests/sync_room.gd"

# Start from a valid idle pose and replace only the repair section.
const EXT := 462
# The same corner in repair squares of 16 cells.
const KEY := CELL/16

func frame_with(a, payload: PackedByteArray) -> PackedByteArray:
	var data:=packet(a)
	data.resize(EXT+28)
	data.encode_u16(EXT+24,payload.size())
	data.append_array(payload)
	data.resize(EXT+ceili((28+payload.size())/30.)*30)
	return data


func offer(key: Vector2i, stamp: int) -> PackedByteArray:
	var data:=PackedByteArray()
	data.resize(8)
	data.encode_s16(0,key.x)
	data.encode_s16(2,key.y)
	data.encode_u32(4,stamp)
	return data


func patch(key: Vector2i, stamp: int, height: int) -> PackedByteArray:
	var data:=offer(key,stamp)
	data.resize(11)
	data[8]=3
	# First cell has a wide signed value. Fill the other 255 with zeros.
	data.encode_u16(9,19)
	data.resize(14)
	data[11]=251
	data.encode_s16(12,height)
	for i in 15: data.append(239)
	data.append(238)
	return data


func invalid():
	var a=rider(1,2,CORNER)
	var b=rider(2,2,CORNER)
	for i in 36:
		tick(a)
		tick(b)
	var pair:=PackedByteArray([2,0])+offer(KEY,1)+offer(KEY+Vector2i.RIGHT,1)
	var empty:=PackedByteArray([0,0])
	var good:=patch(KEY,1,-8)
	var second:=patch(KEY+Vector2i.RIGHT,1,6)
	var far:=Vector2i(6545,-6545)
	b.session._frame(b,frame_with(a,PackedByteArray([1,0])+offer(far,1)))
	b.session._frame(b,frame_with(a,empty+patch(far,1,7)))
	expect(not b.sand.tiles,"distant square cannot create remote terrain")
	for stamp in [0,400,4294967294,4294967295]:
		b.session._frame(b,frame_with(a,PackedByteArray([1,0])+offer(KEY,stamp)))
		b.session._frame(b,frame_with(a,empty+patch(KEY,stamp,-2)))
		expect(not b.sand.tiles,"invalid offer tick "+str(stamp))
	b.session._frame(b,frame_with(a,pair))
	for index in [8,12,20]:
		var wrap:=frame_with(a,empty+good)
		wrap.encode_u32(EXT+index,4294967295)
		b.session._frame(b,wrap)
		expect(not b.sand.tiles,"near-wrap clock rejected")
	for value in [32767,-32768,96,-96]:
		var bad:=patch(KEY+Vector2i.RIGHT,1,value)
		b.session._frame(b,frame_with(a,empty+good+bad))
		expect(not b.sand.tiles and not b.sand.repair.Received,"unsafe last record cancels frame")
	for size in [0,1,18,20,65535]:
		var short:=second.duplicate()
		short.encode_u16(9,size)
		b.session._frame(b,frame_with(a,empty+good+short))
		expect(not b.sand.tiles,"reject wrong record size "+str(size))
	for extra in [PackedByteArray([0]),second.slice(0,9),second.slice(0,-1)]:
		b.session._frame(b,frame_with(a,empty+good+extra))
		expect(not b.sand.tiles,"trailing truncated block")
	b.session._frame(b,frame_with(a,empty+good+second))
	expect(b.sand.repair.Received==2 and absf(b.sand.pixel(CELL.x,CELL.y)+.256)<.001,"original revision survives hostile packets")
	# The hole under a buried machine reaches someone who never saw it dug.
	b.session._frame(b,frame_with(a,PackedByteArray([1,0])+offer(KEY,45)))
	b.session._frame(b,frame_with(a,empty+patch(KEY,45,-66)))
	expect(absf(b.sand.pixel(CELL.x,CELL.y)+2.112)<.002,"a late arrival gets the whole hole")
	a.free()
	b.free()


func shallow():
	var cell:Vector2i=spec.ThinBed()
	var at:Vector2=Vector2(cell)*spec.SandPitch
	var a=rider(1,2,at)
	var b=rider(2,2,at)
	for i in 40:
		tick(a)
		tick(b)
	var key:=cell/16
	b.session._frame(b,frame_with(a,PackedByteArray([1,0])+offer(key,3)))
	b.session._frame(b,frame_with(a,PackedByteArray([0,0])+patch(key,3,-13)))
	expect(not b.sand.tiles,"cannot cut through the local rock floor")
	b.session._frame(b,frame_with(a,PackedByteArray([0,0])+patch(key,3,-1)))
	expect(b.sand.repair.Received==1 and b.sand.pixel(cell.x,cell.y)<0.,"a legal shallow quantized cut survives")
	a.free()
	b.free()


func run():
	invalid()
	shallow()
	print("Sync records: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
