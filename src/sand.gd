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
const NEIGHBOURS := [
	Vector2i.LEFT,
	Vector2i.RIGHT,
	Vector2i.DOWN,
	Vector2i.UP,
	Vector2i(-1, -1),
	Vector2i(1, 1),
	Vector2i(-1, 1),
	Vector2i(1, -1)
]
var bed := {}
var avalanches := {}
var queue: Array[Vector2i] = []
var cursor := 0
var in_flight: Array[Parcel] = []
var tossed := 0.
var shifted := 0.
var clock := 0.
var wind_frame := Vector4.ZERO
var air := Vector3.ZERO
const DOWNWIND := Vector3(-.357, 0., .934)
const CROSSWIND := Vector3(.934, 0., .357)
# At wheel height the heavier grains are sheltered by the boundary layer.
const GRIT_WIND := .13
var horizon: ImageTexture
var data := FileAccess.get_file_as_bytes("res://assets/sand/erg.bin")
var surface: ImageTexture
var tiles := {}
var dirty := {}
var touched := 0

# Three continuous, periodic signals bend the dune crests in two horizontal
# directions and raise the basins vertically. The launch line and staging pads
# stay fixed across seeds. Bilinear sampling matches the RGBA32F vertex sampler.
const WIND_N := 256
const WIND_SCALE := float(WIND_N) / PERIOD
const SHELTERS := [
	Vector2(0, 180),
	Vector2(1130, 928),
	Vector2(-770, -1120),
	Vector2(-1990, 2106),
	Vector2(-5300, 7308),
	Vector2(44, 1148),
	Vector2(6340, -1496)
]
var world_seed: int
var revision := 0
var grains := RandomNumberGenerator.new()
var folds := PackedVector4Array()
var weather: ImageTexture
var phase := Vector2.ZERO


# A packet carries the excavated volume of a portion of tread. The visible
# grit uses its launch velocity but does not add a second copy of that volume.
class Parcel:
	var pos: Vector3
	var velocity: Vector3
	var amount: float
	var update: float
	var age := 0.


func _init(seed_value: int = 0):
	reseed(seed_value)


func reseed(seed_value: int):
	tiles.clear()
	bed.clear()
	dirty.clear()
	in_flight.clear()
	avalanches.clear()
	queue.clear()
	cursor = 0
	touched = 0
	clock = 0.
	tossed = 0.
	shifted = 0.
	phase = Vector2.ZERO
	folds.clear()
	weather = null
	revision += 1
	world_seed = seed_value
	grains.seed = seed_value ^ 0x3541
	if seed_value == 0:
		sample_air()
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	phase = Vector2(rng.randf_range(-123., 123.), rng.randf_range(-123., 123.))
	sample_air()
	folds.resize(WIND_N * WIND_N)
	# Integer wavelengths close at the periodic seam in x and z. Progressively
	# shorter waves carry less displacement to keep the faces rideable.
	for band: int in [3, 5, 7, 10, 14, 22, 33, 52, 75]:
		var angle := rng.randf_range(-PI, PI)
		var frequency := Vector2.from_angle(angle) * band
		var k := frequency.round() * (TAU / WIND_N)
		var bias := rng.randf_range(-PI, PI)
		var dir := Vector2.from_angle(rng.randf_range(-PI, PI))
		var amp := Vector4(dir.x, dir.y, rng.randf_range(-.34, .34), 0.) * (108. / band)
		for j in WIND_N:
			var start := j * WIND_N
			var y := bias + k.y * j
			for i in WIND_N:
				folds[start + i] += amp * sin(y + k.x * i)
	for j in WIND_N:
		for i in WIND_N:
			var coord := (
				Vector2(i if i < WIND_N / 2 else i - WIND_N, j if j < WIND_N / 2 else j - WIND_N)
				/ WIND_SCALE
			)
			var r := 1.
			for a in SHELTERS.size():
				var area: Vector2 = SHELTERS[a]
				var near := 332. if a == 0 else (190. if a == 4 else 106.)
				r = minf(r, smoothstep(near, near + 617., area.distance_to(coord)))
			folds[j * WIND_N + i] *= r


# Integrated downwind and lateral travel (xy) and their derivatives (zw).
# One gust history for physics, blowing sand, tire spray and audio. Only
# simulation time advances this history, so pauses and split views agree.
func airflow(t: float) -> Vector4:
	var a := .74 * t + phase.x
	var b := 1.63 * t + phase.y
	var c := .51 * t + phase.y
	var d := 1.13 * t + phase.x
	return Vector4(
		4.1 * t + 2.6 * sin(a) + .66 * sin(b),
		2.05 * sin(c) + .45 * sin(d),
		4.1 + 1.924 * cos(a) + 1.0758 * cos(b),
		1.0455 * cos(c) + .5085 * cos(d)
	)


func sample_air():
	wind_frame = airflow(clock)
	air = DOWNWIND * wind_frame.z + CROSSWIND * wind_frame.w


func weather_texture() -> ImageTexture:
	if not weather:
		var raster: Image
		if folds.is_empty():
			raster = Image.create(1, 1, false, Image.FORMAT_RGBAF)
			raster.fill(Color.BLACK)
		else:
			raster = Image.create_from_data(
				WIND_N, WIND_N, false, Image.FORMAT_RGBAF, folds.to_byte_array()
			)
		weather = ImageTexture.create_from_image(raster)
	return weather


func displacement(x: float, z: float) -> Vector4:
	if folds.is_empty():
		return Vector4.ZERO
	var u := x * WIND_SCALE
	var v := z * WIND_SCALE
	var i := floori(u)
	var j := floori(v)
	u -= i
	v -= j
	i &= WIND_N - 1
	j &= WIND_N - 1
	var k := (i + 1) & (WIND_N - 1)
	var a := j * WIND_N
	var b := ((j + 1) & (WIND_N - 1)) * WIND_N
	return folds[a + i].lerp(folds[a + k], u).lerp(folds[b + i].lerp(folds[b + k], u), v)


func texture() -> ImageTexture:
	if not surface:
		surface = ImageTexture.create_from_image(
			Image.create_from_data(N, N, false, Image.FORMAT_R16, data)
		)
	return surface


func base(x: float, z: float) -> float:
	var rise := 0.
	if not folds.is_empty():
		var delta := displacement(x, z)
		x += delta.x
		z += delta.y
		rise = delta.z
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
		+ rise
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
	return (
		Vector3(base(x - D, z) - base(x + D, z), 2. * D, base(x, z - D) - base(x, z + D))
		. normalized()
	)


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


# In-flight volume lands where its trajectory intersects the *current* bed,
# including lips thrown up since launch. Stagger updates over four 120 Hz ticks.
func fly():
	var alive := 0
	for packet in in_flight:
		var t := clock - packet.update
		if t >= .032:
			var p := packet.pos
			var v := packet.velocity
			var relative := v - air * GRIT_WIND
			var drag := relative * (.12 * relative.length())
			var dv := (Vector3.DOWN * 9.81 - drag) * t
			var q := p + (v + .5 * dv) * t
			packet.age += t
			var gap := q.y - height(q.x, q.z)
			if gap <= 0. or packet.age >= 2.:
				# Resample the segment crossing so a fast grain does not skip
				# a cell when it hits the uphill wall of a rut.
				var headroom := maxf(0., p.y - height(p.x, p.z))
				var fraction := headroom / maxf(.00001, headroom - gap)
				var hit := p.lerp(q, clampf(fraction, 0., 1.))
				pour(Vector2(hit.x, hit.z) / PITCH, packet.amount)
				tossed -= packet.amount
				continue
			packet.pos = q
			packet.velocity = v + dv
			packet.update = clock
		in_flight[alive] = packet
		alive += 1
	in_flight.resize(alive)


# A repeated slump touches the same bed samples hundreds of times.
func rock(cell: Vector2i) -> float:
	if bed.has(cell):
		return bed[cell]
	if bed.size() > 16384:
		bed.clear()
	var h := base(cell.x * PITCH, cell.y * PITCH)
	bed[cell] = h
	return h


# Move unstable pairs toward the angle of repose. Only changed cells are active.
# A fixed work budget amortizes a collapsing wall across multiple physics steps.
func settle(dt: float, budget := 58):
	clock += dt
	sample_air()
	if not in_flight.is_empty():
		fly()
	budget += mini(176, avalanches.size() / 13)
	var end := mini(queue.size(), cursor + budget)
	while cursor < end:
		var k := queue[cursor]
		cursor += 1
		avalanches.erase(k)
		var offset0 := pixel(k.x, k.y)
		var h0 := rock(k)
		var level := h0 + offset0
		for dir: Vector2i in NEIGHBOURS:
			var n: Vector2i = k + dir
			var offset1 := pixel(n.x, n.y)
			if absf(offset1 - offset0) < .009:
				continue
			var h1 := rock(n)
			var diff := level - (h1 + offset1)
			# Eight downhill directions avoid diamond-shaped banks. Diagonal
			# neighbours span sqrt(2) as much horizontal distance.
			var repose := REPOSE * (1.41421356 if dir.x and dir.y else 1.)
			# A compacted face is stable before the tyre arrives. Only the
			# newly displaced layer flows, even where the seed bends a crest.
			var excess := absf(diff) - maxf(repose, absf(h0 - h1) + .012)
			if excess < .0016:
				continue
			var flux := signf(diff) * (excess * .415 + .0007)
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
) -> Vector3:
	var a := Vector2(last.x, last.z) / PITCH
	var b := Vector2(pos.x, pos.z) / PITCH
	var axis := b - a
	var length := axis.length()
	if length > 11. or (length < .025 and slip < 1.) or load_ratio <= 0.:
		return Vector3.ZERO
	var forward := heading.normalized()
	if forward.is_zero_approx():
		forward = Vector2.UP
	axis = axis / length if length > .105 else forward
	var across := Vector2(axis.y, -axis.x)
	var rad := width * .5 / PITCH
	var margin := rad + 1.1
	var stress := clampf(pow(load_ratio, .77), .04, 2.25)
	# Loose bands between wind-compacted patches give the rut an uneven lip.
	var sorted := sin((pos.x + phase.x) * 1.97 + sin(pos.z * .45)) * sin(pos.z * 2.44 + phase.y)
	stress *= 1. + sorted * .11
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
				(1. - smoothstep(rad * .32, rad + .32, absf(side)))
				* (1. - smoothstep(.0, .96, reach))
			)
			var arc := (
				rotation * radius + (along - length) * PITCH * signf(omega) - absf(side) * .041
			)
			var lug := 1. + .44 * (1. - smoothstep(1., 9., slip)) * cos(TAU * arc / tread)
			var used := maxf(0., -pixel(x, z))
			var amount := blade * stress * profile * lug / (1. + used * (7. - scoop * 5.2))
			add(Vector2i(x, z), -amount)
			removed += amount
			balance += amount * side
	if removed < .0000001:
		return Vector3.ZERO
	var eject := removed * scoop * (.31 + .54 * digging)
	var berm := removed - eject
	balance = clampf(
		.5 + .22 * balance / (removed * rad) + .29 * tanh(lateral_slip * .36), .09, .91
	)
	var count := maxi(1, ceili(length))
	for i in count:
		var center := a.lerp(b, (i + .5) / count)
		var spread := across * (rad + .67 + minf(1.9, absf(lateral_slip) * .21))
		pour(center + spread, berm * balance / count)
		pour(center - spread, berm * (1. - balance) / count)
	var kick := Vector3.ZERO
	if eject > .00000001:
		var packet := Parcel.new()
		var speed := minf(5.8, .72 + .105 * absf(shear)) * grains.randf_range(.73, 1.18)
		var side := grains.randf_range(-.182, .182) * speed + clampf(lateral_slip * .23, -3., 3.)
		var velocity := Vector2(forward.y, -forward.x) * side - forward * speed * signf(shear)
		# Deeper pits engage more of the rising back of the wheel.
		var surface := height(pos.x, pos.z)
		var buried := clampf(-offset(pos.x, pos.z), 0., .45)
		var up := (.98 + speed * .493 + buried * 3.05) * grains.randf_range(.87, 1.13)
		kick = Vector3(velocity.x, up, velocity.y)
		packet.velocity = kick
		packet.pos = Vector3(pos.x, surface + .046, pos.z)
		packet.amount = eject
		packet.update = clock
		in_flight.append(packet)
		tossed += eject
	shifted += removed * PITCH * PITCH
	touched += 1
	return kick
