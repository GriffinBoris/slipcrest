extends RefCounted

# World XZ in metres. A fine, shared, sparse layer sits on the periodic base.
const N := 4096
const STEP := 4.0
const PERIOD := N * STEP
const TILE := 128
const PITCH := 0.078125
const SPAN := TILE * PITCH
const MAX_TILES := 2048
const ZERO := 0.
const REPOSE := .655 * PITCH
const CARDINAL := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.UP]
var avalanches := {}
var queue: Array[Vector2i] = []
var cursor := 0
var in_flight: Array = []
var tossed := 0.
var shifted := 0.
var clock := 0.
var horizon: ImageTexture
var data := FileAccess.get_file_as_bytes("res://assets/sand/erg.bin")
var surface: ImageTexture
var tiles := {}
var dirty := {}
var touched := 0


func texture() -> ImageTexture:
	if not surface:
		surface = ImageTexture.create_from_image(
			Image.create_from_data(N, N, false, Image.FORMAT_R16, data)
		)
	return surface


func base(x: float, z: float) -> float:
	var fx := x / STEP
	var fz := z / STEP
	var i := floori(fx)
	var j := floori(fz)
	fx -= i
	fz -= j
	i = posmod(i, N)
	j = posmod(j, N)
	var a := j * N
	var b := ((j + 1) % N) * N
	var k := (i + 1) % N
	return (
		(
			lerpf(
				lerpf(data.decode_u16((a + i) * 2), data.decode_u16((a + k) * 2), fx),
				lerpf(data.decode_u16((b + i) * 2), data.decode_u16((b + k) * 2), fx),
				fz
			)
			/ 128.0
		)
		- 128.0
	)


func pixel(i: int, j: int) -> float:
	var im: Image = tiles.get(Vector2i(i >> 7, j >> 7))
	if im == null:
		return 0.
	return im.get_pixel(i & 127, j & 127).r


func offset(x: float, z: float) -> float:
	var fx := x / PITCH
	var fz := z / PITCH
	var i := floori(fx)
	var j := floori(fz)
	return lerpf(
		lerpf(pixel(i, j), pixel(i + 1, j), fx - i),
		lerpf(pixel(i, j + 1), pixel(i + 1, j + 1), fx - i),
		fz - j
	)


func height(x: float, z: float) -> float:
	return base(x, z) + offset(x, z)


func normal(x: float, z: float) -> Vector3:
	# Average across the contact patch for stability in narrow ruts.
	var d := .255
	return (
		Vector3(height(x - d, z) - height(x + d, z), 2. * d, height(x, z - d) - height(x, z + d))
		. normalized()
	)


func get_tile(key: Vector2i) -> Image:
	var im: Image = tiles.get(key)
	if im == null:
		if tiles.size() >= MAX_TILES:
			var oldest = tiles.keys()[0]
			tiles.erase(oldest)
			dirty[oldest] = true
		im = Image.create(TILE, TILE, false, Image.FORMAT_RF)
		im.fill(Color.BLACK)
		tiles[key] = im
	dirty[key] = true
	return im


func support(x: float, z: float) -> Vector3:
	const D := .52
	return Vector3(base(x - D, z) - base(x + D, z), 2. * D, base(x, z - D) - base(x, z + D)).normalized()


func shadow_texture() -> ImageTexture:
	if not horizon:
		var bytes := FileAccess.get_file_as_bytes("res://assets/sand/horizon.bin")
		horizon = ImageTexture.create_from_image(
			Image.create_from_data(N, N, false, Image.FORMAT_R8, bytes)
		)
	return horizon


func wake(key: Vector2i):
	if avalanches.has(key):
		return
	queue.append(key)
	avalanches[key] = true


# All values are signed metres. Transfers on the equal-area grid are paired:
# one negative change must reappear as positive volume or as material in flight.
func add(key: Vector2i, amount: float):
	if absf(amount) < .000000001:
		return
	var tile := get_tile(Vector2i(key.x >> 7, key.y >> 7))
	var x := key.x & 127
	var y := key.y & 127
	var value := tile.get_pixel(x, y).r + amount
	tile.set_pixel(x, y, Color(value, 0, 0))
	if absf(value) > .019:
		wake(key)


func pour(at: Vector2, amount: float):
	var i := Vector2i(at.floor())
	var f := at - Vector2(i)
	add(i, amount * (1. - f.x) * (1. - f.y))
	add(i + Vector2i.RIGHT, amount * f.x * (1. - f.y))
	add(i + Vector2i.DOWN, amount * (1. - f.x) * f.y)
	add(i + Vector2i.ONE, amount * f.x * f.y)


# Move unstable pairs toward the angle of repose. Only changed cells are active.
# A fixed work budget amortizes a collapsing wall across multiple physics steps.
func settle(dt: float, budget := 58):
	clock += dt
	while in_flight and in_flight.front()[0] <= clock:
		var packet: Array = in_flight.pop_front()
		pour(packet[1], packet[2])
		tossed -= packet[2]
	budget += mini(176, avalanches.size() / 13)
	var end := mini(queue.size(), cursor + budget)
	while cursor < end:
		var k := queue[cursor]
		cursor += 1
		avalanches.erase(k)
		var offset0 := pixel(k.x, k.y)
		var level := base(k.x * PITCH, k.y * PITCH) + offset0
		for dir in CARDINAL:
			var n: Vector2i = k + dir
			var offset1 := pixel(n.x, n.y)
			if absf(offset1 - offset0) < .004:
				continue
			var diff := level - (base(n.x * PITCH, n.y * PITCH) + offset1)
			var excess := absf(diff) - REPOSE
			if excess < .0016:
				continue
			var flux := signf(diff) * excess * .33
			add(k, -flux)
			add(n, flux)
			wake(k)
			wake(n)
			level -= flux
			offset0 -= flux
	if cursor == queue.size():
		queue.clear()
		cursor = 0
	elif cursor >= 2048 and cursor > queue.size() / 2:
		queue = queue.slice(cursor)
		cursor = 0


# Sweep between loaded contacts. A rolling wheel moves sand laterally. Under
# power, shear scoops additional material out and throws it behind the tyre.
func imprint(
	pos: Vector3,
	last: Vector3,
	width: float,
	load_ratio: float,
	slip: float,
	dt: float,
	rotation := 0.,
	radius := .34,
	omega := 0.,
	heading := Vector2.UP,
	shear := 0.,
	lateral_slip := 0.
) -> void:
	var a := Vector2(last.x, last.z) / PITCH
	var b := Vector2(pos.x, pos.z) / PITCH
	var axis := b - a
	var length := axis.length()
	if length > 11. or (length < .025 and slip < 1.) or load_ratio <= 0.:
		return
	var forward := heading.normalized()
	if forward.is_zero_approx():
		forward = Vector2.UP
	axis = axis / length if length > .105 else forward
	var across := Vector2(axis.y, -axis.x)
	var rad := width * .5 / PITCH
	var margin := rad + 1.1
	var stress := clampf(pow(load_ratio, .77), .04, 2.25)
	var travel := minf(1., length)
	var spin := minf(38., slip) * dt
	var scoop := smoothstep(1.2, 18., absf(shear))
	var digging := 1. - smoothstep(.1, 1.1, length)
	var blade := .012 * travel + .0009 * travel * minf(15., slip) + spin * (.012 + .047 * digging)
	var tread := TAU * radius / (10 if width > .19 else 13)
	var removed := 0.
	var balance := 0.
	for z in range(ceili(minf(a.y, b.y) - margin), floori(maxf(a.y, b.y) + margin) + 1):
		for x in range(ceili(minf(a.x, b.x) - margin), floori(maxf(a.x, b.x) + margin) + 1):
			var local := Vector2(x, z) - a
			var along := local.dot(axis)
			var side := local.dot(across)
			var reach := maxf(-along, along - length)
			if reach > .96 or absf(side) > rad + .32:
				continue
			var profile := (
				(1. - smoothstep(rad * .32, rad + .32, absf(side))) * (1. - smoothstep(.0, .96, reach))
			)
			var arc := rotation * radius + (along - length) * PITCH * signf(omega) - absf(side) * .041
			var lug := 1. + .39 * (1. - smoothstep(1., 9., slip)) * cos(TAU * arc / tread)
			var used := maxf(0., -pixel(x, z))
			var amount := blade * stress * profile * lug / (1. + used * (7. - scoop * 5.2))
			add(Vector2i(x, z), -amount)
			removed += amount
			balance += amount * side
	if removed < .0000001:
		return
	var eject := removed * scoop * (.31 + .54 * digging)
	var berm := removed - eject
	balance = clampf(.5 + .22 * balance / (removed * rad) + .29 * tanh(lateral_slip * .36), .09, .91)
	var count := maxi(1, ceili(length))
	for i in count:
		var center := a.lerp(b, (i + .5) / count)
		var spread := across * (rad + .67 + minf(1.9, absf(lateral_slip) * .21))
		pour(center + spread, berm * balance / count)
		pour(center - spread, berm * (1. - balance) / count)
	if eject > .00000001:
		# A 0.26 s ballistic hop, scattered in deterministic fans from the axle.
		var fan := sin(touched * 7.163)
		var distance := minf(2.4, .16 + .06 * absf(shear)) * (.8 + .25 * cos(touched * 1.765))
		var drift := Vector2(forward.y, -forward.x) * (.32 * fan + lateral_slip * .058)
		var endpoint := b + (drift - forward * distance * signf(shear)) / PITCH
		in_flight.append([clock + .26, endpoint, eject])
		tossed += eject
	shifted += removed * PITCH * PITCH
	touched += 1
