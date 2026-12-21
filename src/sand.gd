extends RefCounted

# World XZ in metres. A fine, shared, sparse layer sits on the periodic base.
const Parks = preload("res://src/parks.gd")
const N := 4096
const STEP := 4.0
const PERIOD := N * STEP
const TILE := 128
const PITCH := 0.0390625
const SPAN := TILE * PITCH
# Keep the working set small. Distant, undisturbed cuts remain lossless
# Zstandard records until a tire, a landing or a moving slope reaches them.
const RESIDENT := 1024
const MAX_TILES := 32768
const MAX_COLD_BYTES := 192 * 1024 * 1024
const BLOCK_BYTES := TILE * TILE * 5
var resident_limit := RESIDENT
var archived := {}
var cold_bytes := 0
var edits := 0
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
var grouped := false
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
static var park_data := PackedByteArray()
var park_surface: ImageTexture
var park_light: ImageTexture
var twilight: ImageTexture
var storm := false
var tiles := {}
# The signed volume and the amount of packed sand are independent. The
# same groove can have a firm floor and a loose shoulder after a slide.
var packing := {}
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
	Vector2(-828, -1104),
	Vector2(-1990, 2106),
	Vector2(-5216, 7240),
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
	var spread := Vector2.ZERO
	var update: float
	var age := 0.


# The wind visits one interleaved strip of a patch at a time, independent of
# the viewport. The lag before erosion preserves crisp just-laid tread.
const FRESH_TIME := 20.
const MAX_FRONTS := 18
var blown := 0.
var slid := 0.
var slides: Array[Slough] = []
var lanes: Array[WindPatch] = []
var records := {}
var lane := 0
var release_time := 0.
var local_lane := 0


class WindPatch:
	var key: Vector2i
	var stamp: float
	var strip := 0


class Slough:
	var position: Vector2
	var direction: Vector2
	var speed: float
	var strength: float
	var width: float
	var age := 0.
	var last: float
	var duration: float
	var transport := 0.
	var undercut := false


func _register_wind(key: Vector2i):
	var record := WindPatch.new()
	record.key = key
	record.stamp = clock + FRESH_TIME
	records[key] = record
	lanes.append(record)


# Called once after restoring the two signed-height and packing dictionaries.
# Expired fronts carry no outstanding mass. All grains are resident in tiles.
func resume_wind():
	lanes.clear()
	records.clear()
	lane = 0
	local_lane = 0
	for key in tiles:
		_register_wind(key)


func _blow():
	if lanes.is_empty():
		return
	lane = (lane + 1) % lanes.size()
	_strip(lanes[lane], lanes.size())


# Large saves may span miles. Spend one additional strip locally, alternating
# riders in a 25 m square. Both get the same changes on the shared surface.
func wind_near(riders: Array):
	if clock < FRESH_TIME or lanes.size() < 96 or riders.is_empty():
		return
	var slots := mini(2, riders.size())
	local_lane = (local_lane + 1) % (25 * slots)
	var rider = riders[local_lane % slots]
	var index := (local_lane / slots * 7) % 25
	var key := Vector2i(floori(rider.p.x / SPAN), floori(rider.p.z / SPAN))
	key += Vector2i(index % 5 - 2, index / 5 - 2)
	var record: WindPatch = records.get(key)
	if record:
		_strip(record, 25 * slots)


func _strip(record: WindPatch, patches: int):
	var key := record.key
	if clock < record.stamp:
		return
	var layer: Image = tiles.get(key)
	if not layer:
		return
	# Diffusion time is based on the interval between visits. A long absence
	# can soften a bank, but can never remove it in a single pass.
	var gust := clampf(.28 + air.length() * .174, .36, 1.57)
	var interval := maxf(4., patches * (128. / 120.))
	var rate := minf(.295, (1. - exp(-interval / 72.)) * gust)
	var dz := 2 + floori(gust * 2.)
	var dx := roundi(dz * air.x / maxf(.8, air.z))
	var row := record.strip * 73
	record.strip = (record.strip + 1) & 127
	if record.strip == 0:
		record.stamp = clock + maxf(0., 4. - patches * (128. / 120.))
	var pressure: Image = packing[key]
	var moved := 0.
	for i in TILE:
		# Spread a visit across the tile rather than advancing a visible line.
		var j := (row + i * 47) & 127
		var value := layer.get_pixel(i, j).r
		if absf(value) < .00025:
			continue
		# Exposed banks shed grains to leeward. A depression catches moving
		# grains from the next windward cell. Never invent sand at a tile seam.
		var sign_d := 1 if value > 0. else -1
		var x := i + sign_d * dx
		var y := j + sign_d * dz
		var peer := layer
		var compact := pressure
		if x < 0 or x > 127 or y < 0 or y > 127:
			var k := key + Vector2i(x >> 7, y >> 7)
			peer = tiles.get(k)
			if not peer:
				continue
			compact = packing[k]
			dirty[k] = true
			x &= 127
			y &= 127
		var other := peer.get_pixel(x, y).r
		var delta := value - other
		if delta * sign_d < .0002:
			continue
		var crust := pressure.get_pixel(i, j).r if value > 0. else compact.get_pixel(x, y).r
		var flux := delta * rate * (1. - .77 * crust)
		layer.set_pixel(i, j, Color(value - flux, 0., 0.))
		peer.set_pixel(x, y, Color(other + flux, 0., 0.))
		var p := compact if flux > 0. else pressure
		var a := x if flux > 0. else i
		var b := y if flux > 0. else j
		var density := p.get_pixel(a, b).r
		if density > 0.:
			p.set_pixel(a, b, Color(density * exp(-32. * absf(flux)), 0., 0.))
		moved += absf(flux)
	if moved > 0.:
		dirty[key] = true
		blown += moved * PITCH * PITCH


# Cutting a steep, weak face releases a shallow moving fan. All transfers
# stay in the terrain grid so another wheel can hit the advancing lip.
func _release(pos: Vector3, width: float, loose: float, stress: float, shear: float):
	if clock < release_time or slides.size() >= MAX_FRONTS or loose < .39 or stress < .33:
		return
	var n := support(pos.x, pos.z)
	var downhill := Vector2(n.x, n.z) / n.y
	var grade := downhill.length()
	if grade < .435 - .087 * smoothstep(7., 21., shear):
		return
	var pressure := .75 + .19 * stress + .02 * shear
	var force := grade - .37 + .08 * smoothstep(7., 21., shear)
	var strength := clampf(force * 4.2 * loose * pressure, .1, 1.)
	var at := Vector2(pos.x, pos.z)
	for front in slides:
		if front.age < .24 and front.position.distance_squared_to(at) < .17:
			return
	var slide := Slough.new()
	slide.position = at + downhill.normalized() * (width * .5 + .05)
	slide.direction = downhill.normalized()
	slide.width = clampf(.17 + width, .26, .54)
	slide.strength = strength
	slide.duration = .65 + strength * 1.16
	slide.speed = .67 + strength * .77
	slide.last = clock
	slides.append(slide)
	release_time = clock + .028


# A wheel spinning in place weakens both lips even on a flat pad. Only
# release the side that actually has a drop into the pit, and only as far
# as its centre. Each lip advects existing sand, without spawning volume.
func _undercut(center: Vector2, side: Vector2, width: float, spin: float):
	if slides.size() >= MAX_FRONTS:
		return
	for front in slides:
		if front.undercut and front.position.distance_squared_to(center) < .16:
			return
	var reach := .5 * width + 1.08 * PITCH
	var floor_y := height(center.x, center.y)
	for sign_d: float in [-1., 1.]:
		var rim := center + side * sign_d * reach
		var grade := (height(rim.x, rim.y) - floor_y) / reach
		if grade < .46 or slides.size() >= MAX_FRONTS:
			continue
		var fan := Slough.new()
		fan.position = rim
		fan.direction = -side * sign_d
		fan.undercut = true
		fan.speed = clampf(.65 + .33 * grade, .83, 1.34)
		fan.duration = reach / fan.speed + .016
		fan.strength = spin * smoothstep(.37, .89, grade)
		fan.last = clock
		fan.width = .22
		slides.append(fan)


func _flow(slide: Slough, dt: float) -> bool:
	slide.age += dt
	if slide.age >= slide.duration:
		return false
	var pos := slide.position
	if not slide.undercut:
		var n := support(pos.x, pos.y)
		var grade := Vector2(n.x, n.z) / n.y
		var steepness := grade.length()
		if steepness < .285:
			return false
		slide.direction = slide.direction.lerp(grade.normalized(), .34).normalized()
		slide.speed = clampf(slide.speed + (steepness - .41) * 4.9 * dt, .68, 2.6)
	var next := pos + slide.direction * slide.speed * dt
	var normal := Vector2(-slide.direction.y, slide.direction.x)
	var fade := 1. - smoothstep(slide.duration * .58, slide.duration, slide.age)
	var half := clampi(roundi(slide.width * .5 / PITCH), 3, 8)
	var transferred := 0.
	for i in range(-half, half + 1):
		var edge := normal * float(i)
		var a := Vector2i((pos / PITCH + edge).round())
		var b := Vector2i((next / PITCH + edge).round())
		if a == b:
			continue
		var source := pixel(a.x, a.y)
		var drop := rock(a) + source - rock(b) - pixel(b.x, b.y)
		var head := drop - .29 * PITCH * Vector2(a - b).length()
		if head <= .0005:
			continue
		var cover := 1. - smoothstep(.39, 1.1, absf(float(i) / half))
		var skin := .0085 * slide.strength * fade * cover * (1. - _packed(a.x, a.y))
		var amount := minf(maxf(0., source + skin), minf(.67 * head, .034 * fade * cover))
		if slide.undercut:
			# Sheared grains can slip down a pit wall below the old
			# surface. Leave the packed floor alone.
			amount = minf(.47 * head, skin * 1.45 + .002 * cover * fade)
		if amount > .00005:
			add(a, -amount, 0., false)
			add(b, amount, 0., false)
			transferred += amount
	slide.position = next
	slide.transport = clampf(transferred / (.015 * (2 * half + 1)), 0., 1.)
	slid += transferred * PITCH * PITCH
	return true


func _cascade():
	for i in range(slides.size() - 1, -1, -1):
		var fan := slides[i]
		var dt := clock - fan.last
		if dt < .04:
			continue
		fan.last = clock
		if not _flow(fan, minf(.06, dt)):
			slides.remove_at(i)


func _init(seed_value: int = 0):
	reseed(seed_value)


func reseed(seed_value: int):
	slides.clear()
	release_time = 0.
	slid = 0.
	blown = 0.
	tiles.clear()
	archived.clear()
	cold_bytes = 0
	edits = 0
	resume_wind()
	packing.clear()
	bed.clear()
	dirty.clear()
	in_flight.clear()
	avalanches.clear()
	grouped = false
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
		(13.8 if storm else 4.1) * t + 2.6 * sin(a) + .66 * sin(b),
		2.05 * sin(c) + .45 * sin(d),
		(13.8 if storm else 4.1) + 1.924 * cos(a) + 1.0758 * cos(b),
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


static func _load_park():
	if park_data.is_empty():
		park_data = FileAccess.get_file_as_bytes("res://assets/sand/park.bin")


func park_texture() -> ImageTexture:
	if not park_surface:
		_load_park()
		park_surface = ImageTexture.create_from_image(
			Image.create_from_data(Parks.SIZE, Parks.SIZE, false, Image.FORMAT_R16, park_data)
		)
	return park_surface


func twilight_texture() -> ImageTexture:
	if not twilight:
		var bytes := FileAccess.get_file_as_bytes("res://assets/sand/twilight.bin")
		twilight = ImageTexture.create_from_image(
			Image.create_from_data(2048, 2048, false, Image.FORMAT_R8, bytes)
		)
	return twilight


func light_texture() -> ImageTexture:
	if not park_light:
		var bytes := FileAccess.get_file_as_bytes("res://assets/sand/park_light.bin")
		park_light = ImageTexture.create_from_image(
			Image.create_from_data(Parks.SIZE, Parks.SIZE, false, Image.FORMAT_RGBA8, bytes)
		)
	return park_light


# One contiguous, non-repeating district sits east of the original seed.
# A 267 m blend around each edge shrinks to 156 m along the western
# shoreline to accommodate the entire graded strip. Match park_mix().
func base(x: float, z: float) -> float:
	var edge := maxf(maxf(x - Parks.X, absf(z)), 755. + (Parks.X - x - 866.) * (267. / 156.))
	if edge >= 1022.:
		return _dunes(x, z)
	var h := park_floor(x, z)
	if edge <= 755.:
		return h
	return lerpf(h, _dunes(x, z), smoothstep(755., 1022., edge))


# Shared with fixed route markers inside the east district.
static func park_floor(x: float, z: float) -> float:
	if park_data.is_empty():
		_load_park()
	var u := x - Parks.X + 1024.
	var v := z + 1024.
	var i := (floori(u) + floori(v) * Parks.SIZE) * 2
	var j := i + Parks.SIZE * 2
	var dx := u - floorf(u)
	return (
		(
			lerpf(
				lerpf(park_data.decode_u16(i), park_data.decode_u16(i + 2), dx),
				lerpf(park_data.decode_u16(j), park_data.decode_u16(j + 2), dx),
				v - floorf(v)
			)
			/ 128.
		)
		- 128.
	)


func _dunes(x: float, z: float) -> float:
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
	var key := Vector2i(i >> 7, j >> 7)
	var im: Image = tiles.get(key)
	if not im and archived.has(key):
		im = _unpack(key)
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


# Hard salt is covered by a much thinner, firmer layer of loose sand.
func playa(x: float, z: float) -> float:
	return 1. - smoothstep(33., 109., maxf(absf(x - 11469.), absf(z) - 620.))


# Wind deposits a thin layer over the large dune shapes. The same function
# runs in surface.gdshaderinc. Integer frequencies preserve the desert seam.
# Return elevation in metres and the loose fraction of the undisturbed bed.
func sheet(x: float, z: float) -> Vector2:
	var u := (x + phase.x) * (TAU / PERIOD)
	var v := (z + phase.y) * (TAU / PERIOD)
	var fold := sin(812. * u + 351. * v + 1.53 * sin(222. * v - 173. * u))
	var pocket := cos(533. * v - 229. * u + 1.21 * fold)
	var softness := clampf(.58 + .23 * fold + .29 * pocket, .10, .99)
	var swell := sin(1753. * v - 732. * u + 1.61 * fold + .76 * pocket)
	var curl := cos(2743. * u + 2292. * v + 1.47 * swell)
	var chop := sin(6113. * v - 1032. * u + 1.87 * curl + fold)
	var height_m := (.038 * swell + .017 * curl + .008 * chop) * (.33 + .79 * softness)
	if absf(x - 11469.) < 109.:
		return Vector2(height_m * (1. - .86 * playa(x, z)), softness)
	return Vector2(height_m, softness)


func height(x: float, z: float) -> float:
	return base(x, z) + sheet(x, z).x + offset(x, z)


func _packed(i: int, j: int) -> float:
	var key := Vector2i(i >> 7, j >> 7)
	var layer: Image = packing.get(key)
	if not layer and archived.has(key):
		_unpack(key)
		layer = packing[key]
	return layer.get_pixel(i & 127, j & 127).r if layer else 0.


func packed(x: float, z: float) -> float:
	var u := x / PITCH
	var v := z / PITCH
	var i := floori(u)
	var j := floori(v)
	return lerpf(
		lerpf(_packed(i, j), _packed(i + 1, j), u - i),
		lerpf(_packed(i, j + 1), _packed(i + 1, j + 1), u - i),
		v - j
	)


# Broad ribbons of loose sand alternating with wind-scoured crust. Keep the
# training lines consistent. Both the pinning window and the waves wrap.
func drift(x: float, z: float) -> float:
	var dx := absf(wrapf(x, -8192., 8192.)) - 48.
	var dz := absf(wrapf(z - 174., -8192., 8192.)) - 420.
	var edge := maxf(dx, dz)
	if edge <= 0.:
		return 0.
	var u := (x + phase.x) * (TAU / PERIOD)
	var v := (z + phase.y) * (TAU / PERIOD)
	var curl := sin(89. * u + 42. * v)
	var stripe := sin(221. * v - 78. * u + 2.37 * curl)
	var lobe := cos(112. * u + 61. * v + 1.8 * sin(73. * v - 29. * u))
	var patch := .71 * stripe + .42 * lobe + .16 * sin(317. * u + 115. * v + 2.4 * stripe)
	var result := (2. * smoothstep(-.84, .84, patch) - 1.) * smoothstep(0., 116., edge)
	if absf(x - 11469.) < 109.:
		return lerpf(result, -1., playa(x, z))
	return result


func looseness(x: float, z: float) -> float:
	var bank := smoothstep(.004, .066, offset(x, z))
	var zone := drift(x, z)
	var fresh := lerpf(sheet(x, z).y, .995 if zone > 0. else .08, .69 * absf(zone))
	return lerpf(fresh * (1. - .82 * packed(x, z)), 1., bank)


func normal(x: float, z: float) -> Vector3:
	# Average across the contact patch for stability in narrow ruts.
	var d := .255
	return (
		Vector3(height(x - d, z) - height(x + d, z), 2. * d, height(x, z - d) - height(x, z + d))
		. normalized()
	)


func encoded_patch(key: Vector2i) -> PackedByteArray:
	if archived.has(key):
		return archived[key]
	var raw: PackedByteArray = tiles[key].get_data()
	raw.append_array(packing[key].get_data())
	return raw.compress(FileAccess.COMPRESSION_ZSTD)


static func images(raw: PackedByteArray) -> Array[Image]:
	var split := TILE * TILE * 4
	return [
		Image.create_from_data(TILE, TILE, false, Image.FORMAT_RF, raw.slice(0, split)),
		Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, raw.slice(split))
	]


# Cameras can inspect a distant patch without activating weather or
# changing which part of the shared sandbox is resident in the solver.
func read_patch(key: Vector2i) -> Array[Image]:
	if tiles.has(key):
		return [tiles[key], packing[key]]
	if archived.has(key):
		return images(archived[key].decompress(BLOCK_BYTES, FileAccess.COMPRESSION_ZSTD))
	return []


func _make_room():
	if tiles.size() < resident_limit:
		return
	var first: Vector2i
	for key in tiles:
		first = key
		break
	var data_block := encoded_patch(first)
	archived[first] = data_block
	cold_bytes += data_block.size()
	lanes.erase(records[first])
	records.erase(first)
	tiles.erase(first)
	packing.erase(first)
	while cold_bytes > MAX_COLD_BYTES or tiles.size() + archived.size() >= MAX_TILES:
		var oldest: Vector2i
		for key in archived:
			oldest = key
			break
		cold_bytes -= archived[oldest].size()
		archived.erase(oldest)
		dirty[oldest] = true


func _unpack(key: Vector2i) -> Image:
	var pair := read_patch(key)
	cold_bytes -= archived[key].size()
	archived.erase(key)
	_make_room()
	tiles[key] = pair[0]
	packing[key] = pair[1]
	_register_wind(key)
	return pair[0]


func get_tile(key: Vector2i) -> Image:
	dirty[key] = true
	edits += 1
	var im: Image = tiles.get(key)
	if im:
		return im
	if archived.has(key):
		return _unpack(key)
	_make_room()
	im = Image.create(TILE, TILE, false, Image.FORMAT_RF)
	im.fill(Color.BLACK)
	tiles[key] = im
	_register_wind(key)
	packing[key] = Image.create(TILE, TILE, false, Image.FORMAT_R8)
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
	# Each relaxation visit covers a 3 by 3 neighbourhood. Under a
	# heavy load share a visit between neighbouring cells. All heights,
	# density samples and volume transfers remain at full resolution.
	if grouped:
		key = Vector2i((key.x >> 1) << 1, (key.y >> 1) << 1)
	if avalanches.has(key):
		return
	queue.append(key)
	avalanches[key] = true


# All values are signed metres. Transfers on the equal-area grid are paired:
# one negative change must reappear as positive volume or as material in flight.
func add(key: Vector2i, amount: float, pressure := 0., enqueue := true):
	if absf(amount) < .000000001:
		return
	var tile := get_tile(Vector2i(key.x >> 7, key.y >> 7))
	var x := key.x & 127
	var y := key.y & 127
	var value := tile.get_pixel(x, y).r + amount
	tile.set_pixel(x, y, Color(value, 0, 0))
	if pressure > 0. or amount > .00025:
		var layer: Image = packing[Vector2i(key.x >> 7, key.y >> 7)]
		var density := layer.get_pixel(x, y).r
		# Rolling pressure packs the floor. Arriving loose grains bury it.
		if pressure > 0.:
			density += (1. - density) * minf(.81, pressure)
		elif density > 0.:
			density *= maxf(0., 1. - amount * 26.)
		layer.set_pixel(x, y, Color(density, 0., 0.))
	if enqueue and absf(value) > (.021 if grouped else .012):
		wake(key)


func pour(at: Vector2, amount: float):
	# A heavy clump from a broadside skid breaks apart on impact. Give it
	# a larger footprint immediately, before the next slope relaxation.
	if amount > .18:
		var count := ceili(amount / .095)
		for j in count:
			var delta := Vector2.from_angle(j * 2.39996323) * (.65 * sqrt(j))
			_splat(at + delta, amount / count)
	else:
		_splat(at, amount)


func _splat(at: Vector2, amount: float):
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
				# A rotating patch releases a fan of grains. Spread its landing
				# across the direction of throw instead of stamping a single mound.
				var at := Vector2(hit.x, hit.z) / PITCH
				if packet.spread.is_zero_approx():
					pour(at, packet.amount)
				else:
					pour(at, packet.amount * .42)
					pour(at + packet.spread, packet.amount * .29)
					pour(at - packet.spread, packet.amount * .29)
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
	if bed.size() > 49152:
		bed.clear()
	var x := cell.x * PITCH
	var z := cell.y * PITCH
	var h := base(x, z) + sheet(x, z).x
	bed[cell] = h
	return h


# Move unstable pairs toward the angle of repose. Only changed cells are active.
# A fixed work budget amortizes a collapsing wall across multiple physics steps.
func settle(dt: float, budget := 88):
	if dt <= 0.:
		return
	clock += dt
	sample_air()
	if clock >= FRESH_TIME:
		_blow()
	if not slides.is_empty():
		_cascade()
	if not in_flight.is_empty():
		fly()
	var pending := avalanches.size()
	grouped = pending > (480 if grouped else 1280)
	budget += mini(61, pending / 14)
	# Avoid repeatedly reactivating a large slope for sub-centimetre
	# movement while both riders are cutting fresh tracks at speed.
	var wake_limit := .0016 + .0074 * smoothstep(1000., 6500., pending)
	# With no airborne soil to land, use the remaining time on the last
	# few banks. Stop when a pair would move less than a couple of mm.
	if in_flight.is_empty() and pending > 0:
		budget += 64
		wake_limit = maxf(wake_limit, .0025)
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
			# The underlying slope is stable. Reject pairs that cannot
			# exceed the threshold before loading their base heights.
			if absf(offset1 - offset0) < .012 + wake_limit:
				continue
			var h1 := rock(n)
			var diff := level - (h1 + offset1)
			# Eight downhill directions avoid diamond-shaped banks. Diagonal
			# neighbours span sqrt(2) as much horizontal distance.
			var repose := REPOSE * (1.41421356 if dir.x and dir.y else 1.)
			# A compacted face is stable before the tyre arrives. Only the
			# newly displaced layer flows, even where the seed bends a crest.
			var excess := absf(diff) - maxf(repose, absf(h0 - h1) + .012)
			if excess < wake_limit:
				continue
			# A packed wall resists shearing. Loose fill on top can slough
			# first. Read the donor only after finding an unstable pair.
			var donor := k if diff > 0. else n
			var compact := _packed(donor.x, donor.y)
			excess -= .0042 * compact
			if excess < wake_limit:
				continue
			var flux := signf(diff) * (excess * .415 + .0007) * (1. - .32 * compact)
			add(k, -flux, 0., false)
			add(n, flux, 0., false)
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
	lateral_slip := 0.,
	loose := .5,
	plunge := 0.,
	caught := 0.,
	sink := 0.,
	drive_load := 0.,
	tread_type := 0
) -> Vector3:
	var a := Vector2(last.x, last.z) / PITCH
	var b := Vector2(pos.x, pos.z) / PITCH
	var axis := b - a
	var length := axis.length()
	if length > 22. or (length < .025 and slip < 1.) or load_ratio <= 0.:
		return Vector3.ZERO
	var forward := heading.normalized()
	if forward.is_zero_approx():
		forward = Vector2.UP
	axis = axis / length if length > .105 else forward
	var across := Vector2(axis.y, -axis.x)
	# Turning broadside exposes the longer contact chord of the buried
	# wheel. The rut follows its projected width across the actual path.
	var chord := 2. * sqrt(maxf(0., sink * (2. * radius - sink)))
	var transverse := absf(axis.cross(forward))
	var span := lerpf(width, maxf(width, chord), transverse * minf(1., caught * 1.4))
	var rad := span * .5 / PITCH
	# A powered tire scrapes along its buried arc. At crawling speed
	# the spinning tread repeatedly collects the banks collapsing onto it.
	# At road speed the ordinary sweep already covers the contact length.
	var loaded := drive_load * smoothstep(1.8, 9., absf(shear)) if shear * omega > 0. else 0.
	var auger := loaded * (1. - smoothstep(.25, 1.4, length))
	# A buried hub loads more of the chassis onto the surrounding
	# bank and recirculates loose fill, reducing effective tread reach.
	var lip := smoothstep(.24, .74, -offset(pos.x, pos.z)) if auger > 0. else 0.
	var patch := 1.92 + auger * maxf(0., minf(chord * .41 / PITCH, 3.85) - 1.92) * (1. - .65 * lip)
	# Project the swept contact onto the grid. A diagonal skid reaches
	# farther into a corner cell than the width or length alone.
	var margin := axis.abs() * patch + across.abs() * (rad + .61)
	var stress := clampf(pow(load_ratio, .77), .04, 2.25)
	# Loose bands between wind-compacted patches give the rut an uneven lip.
	var sorted := sin((pos.x + phase.x) * 1.97 + sin(pos.z * .45)) * sin(pos.z * 2.44 + phase.y)
	stress *= 1. + sorted * .11
	var travel := minf(1., length * .5)
	var spin := minf(38., slip) * dt
	var scoop := smoothstep(1.2, 18., absf(shear))
	var digging := 1. - smoothstep(.2, 2.2, length)
	# A rolling tread squeezes a berm out to each side. Sliding cuts a
	# broader channel. A spinning tire can still excavate a packed floor.
	var slide := smoothstep(.38, 4.8, absf(lateral_slip))
	var blade := (.012 + .0009 * minf(15., slip)) * travel
	blade *= (.64 + .96 * loose + .36 * slide) * (1. + .49 * plunge)
	blade += spin * (.014 + .045 * digging)
	# Take a thicker slice when lugs have broken the crust. Even at
	# full slip the amount removed still depends on load and footprint.
	blade += loaded * (spin * lerpf(.036, .021, auger) + travel * .013) * (.6 + .63 * loose)
	blade += travel * (.051 * caught + .029 * slide * transverse) * (.42 + loose)
	var press := travel * minf(1.6, stress) * (.55 - .31 * scoop)
	# Match the 27 staggered blocks, 13 scoops, 39 close blocks or three
	# steering ribs on the meshes. Sub-cell blocks blend into a slick band.
	var teeth: int = [27, 13, 39, 0][tread_type]
	var phase_rate := teeth * PITCH / radius
	var roll := 1. - smoothstep(1., 9., slip)
	var imprint_strength := roll * (1. - smoothstep(2.48, 4.75, phase_rate))
	var wheel_phase := rotation * teeth
	var forward_roll := signf(omega)
	var removed := 0.
	var balance := 0.
	for z in range(ceili(minf(a.y, b.y) - margin.y), floori(maxf(a.y, b.y) + margin.y) + 1):
		for x in range(ceili(minf(a.x, b.x) - margin.x), floori(maxf(a.x, b.x) + margin.x) + 1):
			var local := Vector2(x, z) - a
			var along := local.dot(axis)
			var side := local.dot(across)
			var reach := maxf(-along, along - length)
			if reach > patch or absf(side) > rad + .61:
				continue
			var profile := (
				(1. - smoothstep(rad * .32, rad + .61, absf(side)))
				* (1. - smoothstep(.0, patch, reach))
			)
			var lug := 1.
			if imprint_strength > .001:
				var track := side / rad
				var arc := wheel_phase + (along - length) * phase_rate * forward_roll
				if tread_type == 1:
					# A paddle leaves a crescent across the entire driven tire.
					var blade_edge := cos(arc - 1.9 * track * track)
					lug += imprint_strength * (.64 * blade_edge + .16 * (2. * blade_edge * blade_edge - 1.))
				elif tread_type == 3:
					lug += roll * .36 * cos(track * 10.5)
				else:
					var stagger := clampf(track * 3., -1., 1.) * 1.32 - absf(track) * 1.34
					lug += imprint_strength * (.49 if tread_type == 0 else .24) * cos(arc + stagger)
			var used := maxf(0., -pixel(x, z))
			var amount := blade * stress * profile * lug / (1. + used * (7. - scoop * 5.2))
			add(Vector2i(x, z), -amount, press * profile * (.32 + .68 * lug))
			removed += amount
			balance += amount * side
	if removed < .0000001:
		return Vector3.ZERO
	var churn := maxf(scoop, (.12 + .38 * loose) * smoothstep(.63, 4.2, absf(shear)))
	churn = maxf(churn, maxf(.8 * slide, plunge))
	# A driven lug scoops a fraction of the berm into the air. Locked
	# brakes and sideways skids still build a wedge at the leading edge.
	var pickup := 0.
	if omega * shear > 0.:
		pickup = smoothstep(2.5, 9.5, absf(shear)) * (.45 + .55 * loose) * (1. - .74 * slide)
	var eject := removed * maxf(churn * (.41 + .44 * digging), pickup * (.65 + .20 * digging))
	# Spill along the sides on a rolling pass. Entrained sand mostly
	# leaves the pit when the tread is spinning much faster than travel.
	eject += (removed - eject) * loaded * (.39 + .2 * auger)
	var berm := removed - eject
	balance = clampf(
		.5 + .22 * balance / (removed * rad) + .29 * tanh(lateral_slip * .36), .09, .91
	)
	# Plow material into a traveling bank at the leading sidewall.
	var shove := berm * minf(.37, .36 * caught) * transverse
	if shove > .000001:
		var wall := Vector2(forward.y, -forward.x) * signf(lateral_slip)
		var ridge := b + wall * ((width * .5 + .087) / PITCH)
		# Distribute the wedge over the loaded length of the sidewall.
		# A fast skid should raise a rounded bank, not a single spike.
		var samples := maxi(3, ceili(2. * rad))
		for i in samples:
			var edge := ridge + forward * rad * (2. * (i + .5) / samples - 1.)
			pour(edge, shove * .63 / samples)
			pour(edge + wall * 1.37, shove * .37 / samples)
		berm -= shove
	var count := maxi(1, ceili(length))
	for i in count:
		var center := a.lerp(b, (i + .5) / count)
		var scatter := grains.randf_range(-.19, .36) * loose
		var spread := across * (rad + 1.18 + scatter * 2. + minf(3.8, absf(lateral_slip) * .42))
		var rows := clampi(ceili(berm / count / .128), 1, 6)
		for row in rows:
			var reach := spread + across * row * 1.15
			pour(center + reach, berm * balance / (count * rows))
			pour(center - reach, berm * (1. - balance) / (count * rows))
	var kick := Vector3.ZERO
	if eject > .00000001:
		var packet := Parcel.new()
		var release := grains.randf()
		var speed := minf(7.5, .89 + .29 * absf(shear) + .68 * slide) * lerpf(.74, 1.23, release)
		speed = lerpf(speed, minf(5.8, .72 + .105 * absf(shear)), digging)
		# A dense core falls back near the cut. A smaller share leaves
		# nearer tread speed and carries loose sand over the low bank.
		var tip := minf(9.8, .93 + .48 * absf(shear))
		var crest := smoothstep(.63 * digging, 1., release)
		speed = lerpf(speed, tip * lerpf(.64 - .31 * digging, 1.24, crest), pickup)
		var side := grains.randf_range(-.182, .182) * speed + clampf(lateral_slip * .61, -4.2, 4.2)
		var velocity := Vector2(forward.y, -forward.x) * side - forward * speed * signf(shear)
		# Deeper pits engage more of the rising back of the wheel.
		var surface := height(pos.x, pos.z)
		var buried := maxf(0., -offset(pos.x, pos.z))
		var up := (
			(.94 + speed * .53 + minf(.45, buried) * 3.05 + plunge * 2.1)
			* grains.randf_range(.78, 1.26)
		)
		# The scooped fraction must clear the lip, or it will fall back
		# into the cut. Flight and deposition still use the live terrain.
		var rim_speed := sqrt(2. * 9.81 * minf(1., buried))
		up += loaded * (.92 + .51 * rim_speed + .78 * release)
		kick = Vector3(velocity.x, up, velocity.y)
		if length > .18:
			var fling := clampf((absf(omega) * radius - absf(shear)) * .077, 0., 1.)
			kick.y += (1.48 * fling + .75 * slide) * (.53 + .62 * loose)
			packet.spread = across * (.68 + .66 * loose + slide) + axis * length * .36
		packet.velocity = kick
		packet.pos = Vector3(pos.x, surface + .046, pos.z)
		packet.amount = eject
		packet.update = clock
		in_flight.append(packet)
		tossed += eject
	if digging * scoop > .5 and stress > .28:
		_undercut(Vector2(pos.x, pos.z), across, width, digging * scoop)
	if length >= .13 or slip >= 2.:
		_release(pos, width, loose, stress, absf(shear))
	shifted += removed * PITCH * PITCH
	touched += 1
	return kick
