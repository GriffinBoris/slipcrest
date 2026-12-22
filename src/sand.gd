extends RefCounted

# World XZ in metres. A fine, shared, sparse layer sits on the periodic base.
const ContactBed = preload("res://src/contact_bed.gd")
const Parks = preload("res://src/parks.gd")
const MX=preload("res://src/basin_mx.gd")
const District = preload("res://src/district.gd")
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
const LEGACY_BYTES := TILE * TILE * 5
const BLOCK_BYTES := TILE * TILE * 9
var resident_limit := RESIDENT
var archived := {}
# Untouched 0.9/0.10 cold patches can pass straight through an upgraded
# save. They acquire the extra channels only when a wheel reopens them.
var legacy_cold := {}
var cold_bytes := 0
var edits := 0
var settled_edits := 0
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
var profiles := {}
var loose_bed := {}
# Evict one cell per miss instead of dropping every active wheel's cache
# together on a long slide. These rings only contain immutable seed data.
var bed_order: Array[Vector2i] = []
var profile_order: Array[Vector2i] = []
var bed_slot := 0
var profile_slot := 0
var avalanches := {}
var grouped := false
var busy := false
var queue: Array[Vector2i] = []
var cursor := 0
var in_flight: Array[Parcel] = []
var tossed := 0.
var shifted := 0.
var clock := 0.
var haul: RefCounted:
	set(value):
		if haul!=value:
			haul=value
			clear_bed()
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
# The buried interface survives a slide or a second tire covering the rut.
# R holds the deepest covered floor below the original sheet in metres.
# G is its compaction before burial. Both are half floats. Only surface
# elevation carries volume, so re-exposing a buried layer cannot add mass.
var substrate := {}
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
static var relief := FileAccess.get_file_as_bytes("res://assets/sand/relief.bin")
var relief_map: ImageTexture
static var flow_map := Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8,
	FileAccess.get_file_as_bytes("res://assets/sand/windfield.bin"))
var flow_tex: ImageTexture
static var drift_map := Image.create_from_data(512,512,false,Image.FORMAT_RGBA8,
	FileAccess.get_file_as_bytes("res://assets/sand/drifts.bin"))
static var drift_tex: ImageTexture

static func drift_texture() -> ImageTexture:
	if not drift_tex:
		var image:=drift_map.duplicate() as Image
		image.generate_mipmaps()
		drift_tex=ImageTexture.create_from_image(image)
	return drift_tex

# A second, independent bed. The quarter-turn warp and integer axes differ
# from the fast ripples, and close exactly on the full desert period.
static func _shelf(u:float,v:float) -> Color:
	var i:=floori(u)
	var j:=floori(v)
	var l:=i&511
	var r:=(i+1)&511
	var t:=j&511
	var b:=(j+1)&511
	return drift_map.get_pixel(l,t).lerp(drift_map.get_pixel(r,t),u-i).lerp(
		drift_map.get_pixel(l,b).lerp(drift_map.get_pixel(r,b),u-i),v-j)



# A packet carries the excavated volume of a portion of tread. The visible
# grit uses its launch velocity but does not add a second copy of that volume.
class Parcel:
	var pos: Vector3
	var velocity: Vector3
	var amount: float
	var spread := Vector2.ZERO
	var update: float
	var age := 0.
	var moisture := 0.
	var bounced := false
	# How much cross section is exposed per unit volume. A rounded dry
	# fragment decelerates faster than a heavy plug of damp tread.
	var fineness := -1.

	func acceleration(wind:Vector3) -> Vector3:
		# The shallow skim across an intact crust still carries the mixed
		# fraction. Sort sizes only when a sidewall opens up a deep bed.
		if fineness<0.:
			var mix_v:=velocity-wind*.13
			return Vector3.DOWN*9.81-mix_v*((.12-.049*moisture)*mix_v.length())
		var relative := velocity - wind * (.064+.132*fineness)
		var area := (.079+.082*fineness)*(1.-.41*moisture)
		return Vector3.DOWN*9.81 - relative*(area*relative.length())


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


# Rebuild the wind schedule for the active surface and its buried layers.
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
	var rider = riders[(local_lane + 1) % slots]
	wind_at(Vector2i(floori(rider.p.x / SPAN), floori(rider.p.z / SPAN)), slots)


func wind_at(key: Vector2i, slots: int):
	if clock < FRESH_TIME or lanes.size() < 96:
		return
	local_lane = (local_lane + 1) % (25 * slots)
	var index := (local_lane / slots * 7) % 25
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
	var rate := minf(.34, (1. - exp(-interval / 72.)) * gust * (1.+.28*smoothstep(4.,8.,air.length())))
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
			dirty[k] = ALL_EDGES
			x &= 127
			y &= 127
		var other := peer.get_pixel(x, y).r
		var delta := value - other
		if delta * sign_d < .0002:
			continue
		var crust := pressure.get_pixel(i, j).r if value > 0. else compact.get_pixel(x, y).r
		var flux := delta * rate * (1. - .77 * crust)
		var a := key * TILE + Vector2i(i, j)
		var b := a + Vector2i(sign_d * dx, sign_d * dz)
		# Moist grain bridges resist wind entrainment. Burial by blowing
		# sand follows the same layer bookkeeping as wheel-thrown fill.
		var cut := maxf(value, other)
		if cut < -.019:
			flux *= 1. - .89 * _bond(a if value > other else b, cut)
		add(a, -flux, 0., false)
		add(b, flux, 0., false)
		moved += absf(flux)
	if moved > 0.:
		dirty[key] = ALL_EDGES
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
	slide.width = clampf(.17 + width + .14*strength*loose, .26, .66)
	slide.strength = strength
	slide.duration = .63 + strength * (1.96 + .79*smoothstep(.66,.95,loose))
	slide.speed = .67 + strength * .89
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


# A bank can stay up while the tire supports it. Once unloaded, move a
# curved slab from the overhanging shoulder into the trench in small steps.
# Storing a future start time on a regular front also preserves a pending
# failure when saving mid-slide. No volume is reserved or created here.
func peel_bank(at: Vector2, inward: Vector2, reach: float, energy: float):
	if slides.size() >= MAX_FRONTS - 3 or energy < .22:
		return
	for fan in slides:
		if fan.undercut and fan.position.distance_squared_to(at) < .18:
			return
	var lip := at - inward * reach
	var drop := height(lip.x, lip.y) - height(at.x, at.y)
	if drop < .057 + .37 * reach:
		return
	var soil := strata(lip.x, lip.y)
	var mobile := (1. - .76 * soil.y * soil.z) * (.48 + .52 * soil.x)
	var strength := smoothstep(.27, 1.04, drop / reach) * energy * mobile
	if strength < .095:
		return
	var fan := Slough.new()
	fan.position = lip
	fan.direction = inward
	fan.speed = .54 + .68 * sqrt(strength)
	fan.width = .32 + .44 * strength
	fan.last = clock + .092 + .215 * (1. - mobile)
	fan.strength = minf(1.5, strength * 1.6)
	fan.duration = reach / fan.speed
	fan.undercut = true
	slides.append(fan)


func _flow(slide: Slough, dt: float) -> bool:
	slide.age += dt
	if slide.age >= slide.duration:
		return false
	var pos := slide.position
	var headroom := 0.
	var entrain := 1.
	if not slide.undercut:
		var n := support(pos.x, pos.y)
		var grade := Vector2(n.x, n.z) / n.y
		# Project gravity onto the current flow. At a dune toe the grade can
		# reverse. Keep the front moving forward until its momentum runs out.
		var along := grade.dot(slide.direction)
		if along > .03:
			var local := normal(pos.x, pos.y)
			var fall := grade.lerp(Vector2(local.x, local.z) / local.y, .27)
			var turn := .34 * smoothstep(.03, .28, along)
			slide.direction = slide.direction.lerp(fall.normalized(), turn).normalized()
			along = grade.dot(slide.direction)
		var mobility := strata(pos.x, pos.y)
		var friction := .387 + .091 * (1. - mobility.x) + .21 * mobility.y
		# Loose grains picked up along a steep face dilute the momentum.
		# On the flat only the moving layer travels, decelerating at mu*g.
		entrain = smoothstep(.12, .42, along)
		var accel := (along - friction) * lerpf(9.81, 5.1, entrain)
		slide.speed = clampf(slide.speed + accel * dt, .0, 3.1)
		if slide.speed < .24:
			return false
		# A moving lip can overrun small ridges, but cannot cross an obstacle
		# taller than its remaining kinetic head. No mass lives in the front.
		headroom = minf(.11, slide.speed * slide.speed / (2. * 9.81))
		# Faster dry slides entrain grains on both margins of the fan.
		slide.width = minf(1.54, slide.width + dt * slide.speed * (.064 + .16 * mobility.x))
	var next := pos + slide.direction * slide.speed * dt
	var across := Vector2(-slide.direction.y, slide.direction.x)
	var fade := 1. - smoothstep(slide.duration * .58, slide.duration, slide.age)
	var half := clampi(roundi(slide.width * .5 / PITCH), 3, 20)
	var transferred := 0.
	for i in range(-half, half + 1):
		# A curved leading edge advances through the centre first. The
		# trailing shoulders draw a fan instead of a long straight furrow.
		var trail := minf(.24, slide.width * .21) * pow(float(i) / half, 2.)
		var edge := across * float(i) - slide.direction * (0. if slide.undercut else trail / PITCH)
		var a := Vector2i((pos / PITCH + edge).round())
		var b := Vector2i((next / PITCH + edge).round())
		if a == b:
			continue
		var source := pixel(a.x, a.y)
		var level := rock(a) + source
		var drop := level - rock(b) - pixel(b.x, b.y)
		var room := headroom * smoothstep(.0, .007, source)
		var span := Vector2(b - a)
		var head := drop - .29 * PITCH * span.length() + room
		if head <= .0005:
			continue
		# A fast front can travel up to five cells between visits. A narrow
		# intervening bank still intercepts the flow, even with a low far side.
		if span.length_squared() > 2.:
			var samples := maxi(absi(a.x - b.x), absi(a.y - b.y))
			var blocked := false
			for j in range(1, samples):
				var cell := a + Vector2i((span * (float(j) / samples)).round())
				if rock(cell) + pixel(cell.x, cell.y) > level + room:
					blocked = true
					break
			if blocked:
				continue
		var cover := 1. - smoothstep(.39, 1.1, absf(float(i) / half))
		var mobile := (1. - _packed(a.x, a.y)) * (1. - .85 * _bond(a, source))
		# A fractured shoulder breaks unevenly across the face. A grain
		# that has settled before release stays put (head tested above).
		var slab := .0085
		if slide.undercut and slide.width >= .31:
			slab = .018 + .007 * sin(a.x * .53 + sin(a.y * .37) + phase.x)
		var skin := (slab if slide.undercut else .014 * entrain) * slide.strength * fade * cover
		skin *= mobile
		# Some grains fall out of the moving sheet at each step. A packed
		# shoulder captures more than a loose bed. The remainder builds a
		# terminal lobe as the leading edge slows or meets another ridge.
		var supply := maxf(0., source + skin) * (.55 + .43 * mobile)
		var amount := minf(supply, minf(.67 * head, .034 * fade * cover))
		if slide.undercut:
			# Sheared grains can slip down a pit wall below the old
			# surface. Leave the packed floor alone.
			amount = minf(.47 * head, skin * 1.45 + .002 * cover * fade)
		if amount > .00005:
			add(a, -amount, 0., false)
			add(b, amount, 0., false)
			if amount > .018:
				wake(b)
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
	sky_offset = 0.
	slides.clear()
	release_time = 0.
	slid = 0.
	blown = 0.
	tiles.clear()
	archived.clear()
	legacy_cold.clear()
	cold_bytes = 0
	edits = 0
	settled_edits = 0
	resume_wind()
	packing.clear()
	substrate.clear()
	clear_bed()
	dirty.clear()
	in_flight.clear()
	avalanches.clear()
	grouped = false
	busy = false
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
# The day cycle carries a seeded gust front. Integrate its smooth ramp
# analytically so grains, sky and replay have no jump when the wind shifts.
var fronts := false
var sky_offset := 0.


func front_age(t: float) -> float:
	return fposmod(t + sky_offset - 52. - float(world_seed % 69) + 340., 720.) - 340.


func _wind_ramp(t: float) -> float:
	if t > 16.:
		return t - 8.
	if t <= 0.:
		return 0.
	var u := t / 16.
	return 16. * u * u * u * (1. - u * .5)


func airflow(t: float) -> Vector4:
	var a := .74 * t + phase.x
	var b := 1.63 * t + phase.y
	var c := .51 * t + phase.y
	var d := 1.13 * t + phase.x
	var pace := 13.8 if storm else 4.1
	var extra := 0.
	if fronts:
		var age := front_age(t)
		pace += 10.3 * (smoothstep(0., 16., age) - smoothstep(0., 16., age - 48.))
		var cycles := floorf((t + sky_offset - 52. - float(world_seed % 69) + 340.) / 720.)
		extra = 10.3 * (cycles * 48. + _wind_ramp(age) - _wind_ramp(age - 48.))
	return Vector4(
		(13.8 if storm else 4.1) * t + extra + 2.6 * sin(a) + .66 * sin(b),
		2.05 * sin(c) + .45 * sin(d),
		pace + 1.924 * cos(a) + 1.0758 * cos(b),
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
		var h0 := _dunes(x,z)
		if haul and absf(x-149.)<94. and absf(z+123.)<174.:
			return MX.surface(Vector2(x,z),h0)
		# Grade a smooth takeoff and a rounded backslope. Match the
		# visible bed in surface.gdshaderinc, including the lateral taper.
		if absf(x)<12. and z>30. and z<65.:
			var rise := .55*smoothstep(30.,42.,z)*(1.-smoothstep(53.,65.,z))
			return h0+rise*(1.-smoothstep(4.,12.,absf(x)))
		if x>=-536. and x<=426. and z>=-326. and z<=810. and (x < -120. or x>249.):
			return District.shape(Vector2(x,z),self,h0)
		return h0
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
		im = _cold_channel(key, 0)
	if im == null:
		return 0.
	return im.get_pixel(i & 127, j & 127).r


func offset(x: float, z: float) -> float:
	var fx := x / PITCH
	var fz := z / PITCH
	var i := floori(fx)
	var j := floori(fz)
	# Within a tile all four bilinear taps share the same image. Only
	# borrow across boundaries on the last row or column.
	var a := i & 127
	var b := j & 127
	if a<127 and b<127:
		var key := Vector2i(i>>7,j>>7)
		var surface_image: Image = tiles.get(key)
		if not surface_image and archived.has(key):
			surface_image = _cold_channel(key,0)
		if not surface_image:
			return 0.
		return lerpf(
			lerpf(surface_image.get_pixel(a,b).r,surface_image.get_pixel(a+1,b).r,fx-i),
			lerpf(surface_image.get_pixel(a,b+1).r,surface_image.get_pixel(a+1,b+1).r,fx-i),fz-j)
	return lerpf(
		lerpf(pixel(i, j), pixel(i + 1, j), fx - i),
		lerpf(pixel(i, j + 1), pixel(i + 1, j + 1), fx - i),
		fz - j
	)


# Height is encoded at 1.25 mm per unit. Bilinear interpolation uses the
# same texel centres as the vertex shader. Slopes and shelter occupy GBA.
static func _ridge(u: float, v: float) -> float:
	var i := floori(u)
	var j := floori(v)
	var left := (i & 1023) * 4
	var right := ((i + 1) & 1023) * 4
	var a := (j & 1023) * 4096
	var b := ((j + 1) & 1023) * 4096
	return lerpf(
		lerpf(relief[a + left], relief[a + right], u - i),
		lerpf(relief[b + left], relief[b + right], u - i), v - j
	) - 128.


func relief_texture() -> ImageTexture:
	if not relief_map:
		var image := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBA8, relief)
		image.generate_mipmaps()
		relief_map = ImageTexture.create_from_image(image)
	return relief_map


func flow_texture() -> ImageTexture:
	if not flow_tex:
		flow_tex = ImageTexture.create_from_image(flow_map)
	return flow_tex


# Match the GPU half-texel offset, including the last row and column.
static func _gust_sample(u: float, v: float) -> Color:
	var i := floori(u)
	var j := floori(v)
	var a := i & 255
	var b := (i + 1) & 255
	var c := j & 255
	var d := (j + 1) & 255
	return flow_map.get_pixel(a, c).lerp(flow_map.get_pixel(b, c), u - i).lerp(
		flow_map.get_pixel(a, d).lerp(flow_map.get_pixel(b, d), u - i), v - j)


# Two independent directions and scales of smooth, band-limited noise.
# The seed shifts these by different amounts relative to the crests.
func flow_at(x: float, z: float) -> Color:
	var scale := 1.
	if x > 11266. and x < 13310. and absf(z) < 1022.:
		var edge := maxf(maxf(x - Parks.X, absf(z)), 755. + (Parks.X - x - 866.) * (267. / 156.))
		scale = smoothstep(755., 1022., edge)
		if scale == 0.:
			return Color(0., 0., 0., 0.)
	# Keep the prepared approach and the park's timed lanes on their
	# graded surfaces. Wrap only the launch site at the desert boundary.
	var mx := wrapf(x, -8192., 8192.) if absf(x) > 8192. else x
	var mz := wrapf(z, -8192., 8192.) if absf(z) > 8192. else z
	var margin := maxf(absf(mx), absf(mz - 174.) - 420.)
	if margin <= 5.:
		return Color(0., 0., 0., 0.)
	scale *= smoothstep(5., 17., margin)
	var u := (x + 2.3 * phase.x) / 64.
	var v := (z - 1.7 * phase.y) / 64.
	var gust := _gust_sample(41.*u + 17.*v, 41.*v - 17.*u)
	var front := _gust_sample(13.*u - 8.*v, 13.*v + 8.*u)
	return (gust * 1.42 + front * 1.04 - Color(1.23, 1.23, 1.23, 1.23)) * scale


func wind_bed(x: float, z: float) -> float:
	return _wind_bed(x, z, flow_at(x, z))


func _wind_bed(x: float, z: float, flow: Color) -> float:
	var strength := 1.
	if x > 11266. and x < 13310. and absf(z) < 1022.:
		var edge := maxf(maxf(x - Parks.X, absf(z)), 755. + (Parks.X - x - 866.) * (267. / 156.))
		strength = smoothstep(755., 1022., edge) * (1. - playa(x, z))
		if strength == 0.:
			return 0.
	# The starter jumps and the six parking pads are graded. Wrap the
	# feathered edges with the rest of the original riding district.
	var mx := wrapf(x, -8192., 8192.) if absf(x) > 8192. else x
	var mz := wrapf(z, -8192., 8192.) if absf(z) > 8192. else z
	var margin := maxf(absf(mx), absf(mz - 174.) - 420.)
	if margin < 10.:
		strength *= .18 + .82 * smoothstep(2.6, 6.7, margin)
		strength *= smoothstep(2.8, 8.5, maxf(absf(mx), absf(mz)))
	elif absf(mx - 1130.) < 9. or absf(mx + 828.) < 9. or absf(mx + 1990.) < 9. or absf(mx + 5216.) < 9. or absf(mx - 44.) < 9.:
		for i in range(1, 6):
			var pad: Vector2 = SHELTERS[i]
			strength *= smoothstep(2.8, 8.5, maxf(absf(mx - pad.x), absf(mz - pad.y)))
	if strength == 0.:
		return 0.
	var a := (x + phase.x) / 16.
	var b := (z + phase.y) / 16.
	# Bend young ripples with the gusts. The deeper, broader bank follows
	# an older wind, so holes and intersections do not repeat with it.
	var dx := (2.2 * flow.r + .44 * flow.b) / 16.
	var dz := (2.65 * flow.g - .38 * flow.a) / 16.
	var high := _ridge(479.*(a + dx) + 181.*(b + dz), 479.*(b + dz) - 181.*(a + dx))
	var low := _ridge(191.*(a - dz) + 147.*(b + dx) + 177., 219.*(b + dx) - 151.*(a - dz) + 359.)
	var deposit := clampf(1. + .69 * flow.b - .47 * flow.a, .21, 1.36)
	var bank := clampf(.64 + .59 * flow.a - .18 * flow.b, .14, 1.18)
	var swell:=0.
	if haul:
		# Crosswind plus an independent, slower bend prevents the underlying
		# drift from resurfacing intact at its nominal 68 metre period.
		var u:=(a+2.45*dz+.32*flow.b)*.5
		var v:=(b-2.45*dx+.32*flow.a)*.5
		var shelf:=_shelf(211.*u-117.*v+37.,117.*u+211.*v+291.)
		var pocket:=smoothstep(.075,.93,shelf.a+.23*flow.b-.18*flow.a)
		deposit*=.16+.89*pocket
		bank*=.31+.49*pocket+.19*clampf(.5+flow.r,0.,1.)
		swell=(shelf.r*255.-128.)*(.87+.19*flow.b-.16*flow.a)
	return strength*.00125*(high*deposit+low*bank+swell)


# Hard salt is covered by a much thinner, firmer layer of loose sand.
func playa(x: float, z: float) -> float:
	return 1. - smoothstep(33., 109., maxf(absf(x - 11469.), absf(z) - 620.))


# Wind deposits a thin layer over the large dune shapes. The same function
# runs in surface.gdshaderinc. Integer frequencies preserve the desert seam.
# Return elevation in metres and the loose fraction of the undisturbed bed.
func sheet(x: float, z: float) -> Vector2:
	var flow := flow_at(x, z)
	var u := (x + phase.x + 3.7 * flow.g) * (TAU / PERIOD)
	var v := (z + phase.y - 3.2 * flow.r) * (TAU / PERIOD)
	var fold := sin(812. * u + 351. * v + 1.53 * sin(222. * v - 173. * u))
	var pocket := cos(533. * v - 229. * u + 1.21 * fold)
	var softness := clampf(.58 + .23 * fold + .29 * pocket + .27 * flow.b - .16 * flow.a, .10, .99)
	var swell := sin(1753. * v - 732. * u + 1.61 * fold + .76 * pocket + 3.1 * flow.b)
	var curl := cos(2743. * u + 2292. * v + 1.47 * swell + 2.2 * flow.a)
	var chop := sin(6113. * v - 1032. * u + 1.87 * curl + fold)
	var height_m := (.038 * swell + .017 * curl + .008 * chop) * (.33 + .79 * softness)
	if haul:
		height_m*=.45+.47*smoothstep(-.42,.55,flow.b-.68*flow.a)
	if absf(x - 11469.) < 109.:
		height_m *= 1. - .86 * playa(x, z)
	var road := District.ground(x,z) if x< -140. or x>250. else 0.
	var pad:=road
	var press:=0.
	var mx:=0.
	var d:=8.
	if haul:
		d=8.*(1.-haul.track(x,z))
		if absf(x-149.)<58. and absf(z+123.)<138.:
			mx=MX.prepared(Vector2(x,z))
			road=maxf(road,.52*mx)
		road=maxf(road,.82*(1.-smoothstep(2.8,5.4,d)))
		press=(1.-smoothstep(.08,.49,absf(d-1.12)))*.035
	var top:=(height_m+_wind_bed(x,z,flow))*(1.-.94*road)-press
	if pad>0. or d<5.4 or mx>0. or absf(x-11469.)<109.:
		top+=ContactBed.lift(x,z,d,pad,mx,playa(x,z))
	return Vector2(top,lerpf(softness,.08,road))


func height(x: float, z: float) -> float:
	return base(x, z) + sheet(x, z).x + offset(x, z)


# Support the casing over a patch, not a single loose clod. At cell centres
# the four half-pitch samples form a 1:2:1 tent in both axes. Keep the fine
# deformation grid intact for mass transport, persistence and network edits.
func tire_height(x: float, z: float) -> float:
	var level := height(x,z)
	if tiles.is_empty() and archived.is_empty():
		return level
	var center := offset(x,z)
	var amount := smoothstep(.058,.11,absf(center))
	if amount <= 0.:
		return level
	const D := PITCH * .5
	var patch := (offset(x-D,z-D)+offset(x+D,z-D)+offset(x-D,z+D)+offset(x+D,z+D)) * .25
	return level + (patch - center) * amount


func _packed(i: int, j: int) -> float:
	var key := Vector2i(i >> 7, j >> 7)
	var layer: Image = packing.get(key)
	if not layer and archived.has(key):
		layer = _cold_channel(key, 1)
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


func _fresh(x: float, z: float) -> float:
	return _looseness(x,z,sheet(x,z).y)


func _looseness(x: float, z: float, softness: float) -> float:
	var zone := drift(x, z)
	var value := lerpf(softness, .995 if zone > 0. else .08, .69 * absf(zone))
	return lerpf(value,.08,District.ground(x,z)) if x< -140. or x>250. else value


# A thin dry sheet rests on denser wind-packed strata. A second, longer
# wavelength field sets the moisture available in a deep cut. Both fields
# meet across the 16 km seam and follow the shader's world-space phase.
# X is cap thickness in metres. Y is the relative moisture at depth.
func profile(x: float, z: float, fresh: float) -> Vector2:
	var u := (x + phase.x) * (TAU / PERIOD)
	var v := (z + phase.y) * (TAU / PERIOD)
	var seam := sin(243. * u + 119. * v + 1.47 * sin(58. * v - 77. * u))
	var basin := cos(51. * u - 108. * v + 1.61 * seam)
	var damp := (.16 + .78 * smoothstep(-.68, .93, basin)) * (1. - playa(x, z))
	return Vector2(.054 + .16 * fresh + .034 * seam, damp)


# Only exposed deep faces need a cached soil profile for the bank
# solver. A damp, consolidated donor resists both shear and wind.
func _bond(cell: Vector2i, cut: float) -> float:
	if cut >= -.019:
		return 0.
	var layer: Vector2 = profiles.get(cell, Vector2.ZERO)
	if layer.x == 0.:
		if profile_order.size() == 32768:
			profiles.erase(profile_order[profile_slot])
			profile_order[profile_slot] = cell
			profile_slot = (profile_slot + 1) & 32767
		else:
			profile_order.append(cell)
		var x := cell.x * PITCH
		var z := cell.y * PITCH
		# The bank solver already sampled this cell to test the grade.
		var fresh := _looseness(x,z,loose_bed[cell]) if loose_bed.has(cell) else _fresh(x,z)
		layer = profile(x, z, fresh)
		profiles[cell] = layer
	var firm := smoothstep(.50 * layer.x, 1.53 * layer.x, -cut)
	if firm <= .0:
		return .0
	var cover := smoothstep(.012, .079, cut + _floor_at(cell.x, cell.y))
	var wet := layer.y * (.06 + .94 * smoothstep(.72 * layer.x, layer.x + .30, -cut))
	return firm * (1. - cover) * (.23 + .77 * wet)


func _floor_at(i: int, j: int) -> float:
	var k := Vector2i(i >> 7, j >> 7)
	var floor_map: Image = substrate.get(k)
	if not floor_map and archived.has(k):
		floor_map = _cold_channel(k, 2)
	return floor_map.get_pixel(i & 127, j & 127).r if floor_map else 0.


func buried_floor(x: float, z: float) -> float:
	var u := x / PITCH
	var v := z / PITCH
	var i := floori(u)
	var j := floori(v)
	return lerpf(
		lerpf(_floor_at(i, j), _floor_at(i + 1, j), u - i),
		lerpf(_floor_at(i, j + 1), _floor_at(i + 1, j + 1), u - i),
		v - j
	)


# X is available loose sand, Y is effective moisture and Z is the exposed
# consolidated fraction. A partially refilled trench can be soft under the
# tire even when it lies well below the original bed. All three quantities
# are normalized indices. No moving water or separate mass enters the grid.
func strata(x: float, z: float) -> Vector3:
	var cut := offset(x, z)
	var fresh := _fresh(x, z)
	var layer := profile(x, z, fresh)
	var cover := smoothstep(.012, .079, cut + buried_floor(x, z))
	var firm := smoothstep(.50 * layer.x, 1.53 * layer.x, -cut) * (1. - cover)
	var wet := layer.y * (.06 + .94 * smoothstep(.72 * layer.x, layer.x + .30, -cut))
	wet *= 1. - .76 * cover
	var loose := fresh * (1. - .38 * firm) * (1. - .15 * wet * firm)
	# Loads can consolidate the refill too. The buried floor is excluded
	# from the active pressure image until a wheel reaches it again.
	var compact := packed(x, z)
	loose = lerpf(loose, 1., cover) * (1. - .82 * compact)
	return Vector3(loose, wet, firm)


func looseness(x: float, z: float) -> float:
	return strata(x, z).x


func normal(x: float, z: float, d := .255) -> Vector3:
	# Tires average across the contact patch for stability in narrow ruts.
	# Airborne impacts resolve the individual face of the rut instead.
	return (
		Vector3(height(x - d, z) - height(x + d, z), 2. * d, height(x, z - d) - height(x, z + d))
		. normalized()
	)


func patch_bytes(key: Vector2i) -> int:
	return LEGACY_BYTES if legacy_cold.has(key) else BLOCK_BYTES


func encoded_patch(key: Vector2i) -> PackedByteArray:
	if archived.has(key):
		return archived[key]
	var raw: PackedByteArray = tiles[key].get_data()
	raw.append_array(packing[key].get_data())
	raw.append_array(substrate[key].get_data())
	return raw.compress(FileAccess.COMPRESSION_ZSTD)


static func images(raw: PackedByteArray) -> Array[Image]:
	var split := TILE * TILE * 4
	var below := (
		Image.create(TILE, TILE, false, Image.FORMAT_RGH)
		if raw.size() == LEGACY_BYTES
		else Image.create_from_data(TILE, TILE, false, Image.FORMAT_RGH, raw.slice(LEGACY_BYTES))
	)
	return [
		Image.create_from_data(TILE, TILE, false, Image.FORMAT_RF, raw.slice(0, split)),
		Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, raw.slice(split, LEGACY_BYTES)),
		below
	]


# Cameras can inspect a distant patch without activating weather or
# changing which part of the shared sandbox is resident in the solver.
func read_patch(key: Vector2i) -> Array[Image]:
	if tiles.has(key):
		return [tiles[key], packing[key], substrate[key]]
	if archived.has(key):
		return images(archived[key].decompress(patch_bytes(key), FileAccess.COMPRESSION_ZSTD))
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
	substrate.erase(first)
	while cold_bytes > MAX_COLD_BYTES or tiles.size() + archived.size() >= MAX_TILES:
		var oldest: Vector2i
		for key in archived:
			oldest = key
			break
		cold_bytes -= archived[oldest].size()
		archived.erase(oldest)
		legacy_cold.erase(oldest)
		dirty[oldest] = ALL_EDGES


func _cold_channel(key: Vector2i, channel: int) -> Image:
	var height_map := _unpack(key)
	if channel == 0:
		return height_map
	return packing[key] if channel == 1 else substrate[key]


func _unpack(key: Vector2i) -> Image:
	var pair := read_patch(key)
	cold_bytes -= archived[key].size()
	archived.erase(key)
	legacy_cold.erase(key)
	_make_room()
	tiles[key] = pair[0]
	packing[key] = pair[1]
	substrate[key] = pair[2]
	_register_wind(key)
	return pair[0]


# A neighbouring clipmap tile borrows the first row/column. Interior
# edits need one upload, not four. Direct image access dirties all seams.
const EDGE_X := 1
const EDGE_Y := 2
const ALL_EDGES := 7


func get_tile(key: Vector2i, edges := ALL_EDGES) -> Image:
	dirty[key] = edges | int(dirty.get(key,0))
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
	substrate[key] = Image.create(TILE, TILE, false, Image.FORMAT_RGH)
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
	if busy:
		# At extreme loads (e.g. two trucks downhill), adjoining
		# 3x3 passes cover the grid without overlap. Stagger the rows
		# so neighbouring tracks do not share a straight grid seam.
		key.y += 1 - posmod(key.y + 1, 3)
		key.x += 1 - posmod(key.x + 1 + hash(key.y), 3)
	elif grouped:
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
	var patch := Vector2i(key.x >> 7, key.y >> 7)
	var x := key.x & 127
	var y := key.y & 127
	var edges := (ALL_EDGES if y==0 else EDGE_X) if x==0 else (EDGE_Y if y==0 else 0)
	var tile: Image
	if not edges and dirty.has(patch):
		tile = tiles.get(patch)
	if tile:
		edits += 1
	else:
		tile = get_tile(patch,edges)
	var previous := tile.get_pixel(x, y).r
	var value := previous + amount
	tile.set_pixel(x, y, Color(value, 0, 0))
	if pressure != 0. or amount > .00025 or value < -.006:
		var layer: Image = packing[patch]
		var packed_before := layer.get_pixel(x, y).r
		var density := packed_before
		if previous < -.006 or value < -.006:
			var below: Image = substrate[patch]
			var floor_data := below.get_pixel(x, y)
			if amount > 0. and -previous >= floor_data.r - .0005:
				# First arrival of loose cover traps the consolidated surface.
				below.set_pixel(x, y, Color(-previous, density, 0.))
			elif amount < 0. and floor_data.r > 0.:
				# Crossing the buried interface restores the pressure of the
				# old bed. Another cut below it exposes fresh native sand.
				var cover := value + floor_data.r
				if cover <= .012 and previous + floor_data.r > -.0005:
					density = maxf(density, floor_data.g * (1. - smoothstep(.0, .012, cover)))
		if pressure > 0.:
			density += (1. - density) * minf(.81, pressure)
		elif pressure < 0.:
			# Shear opens voids in the surface layer without changing its mass.
			density *= maxf(0., 1. + pressure)
		elif amount > 0. and density > 0.:
			density *= maxf(0., 1. - amount * 26.)
		if density != packed_before:
			layer.set_pixel(x, y, Color(density, 0., 0.))
	if enqueue and absf(value) > (.021 if grouped else .012):
		wake(key)


func pour(at: Vector2, amount: float, lateral := false):
	# A heavy clump from a broadside skid breaks apart on impact. Give it
	# a larger footprint immediately, before the next slope relaxation.
	# A clod landing on a fresh lip rolls down the sides immediately.
	# Distribute its volume over the new footprint before the queued
	# relaxation pass can catch up with a fast wheel.
	if lateral and amount > .04:
		var cell := Vector2i(at.round())
		var top := pixel(cell.x, cell.y)
		var spill := smoothstep(.10, .24, top + amount * .54)
		if spill > 0.:
			var spread := lerpf(.66, 2.35, spill)
			var pieces := clampi(ceili(amount / .064), 5, 36)
			for j in pieces:
				var ray := Vector2.from_angle((j + 1) * 2.39996323)
				_splat(at + ray * (spread * sqrt(j + .3)), amount / pieces)
			return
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


# Fast packets can cross several cells in one flight update. Near the bed,
# bracket the first crossing along the segment, including a ridge with clear
# air on the other side. Only the last substep needs linear interpolation.
func _crossing(p: Vector3, q: Vector3, gap: float, run: float) -> float:
	var clearance := maxf(0., p.y - height(p.x, p.z))
	var steps := clampi(ceili(run / (1.25 * PITCH)), 1, 6)
	for j in range(1, steps + 1):
		var step_gap := gap
		if j < steps:
			var t := float(j) / steps
			var point := p.lerp(q, t)
			step_gap = point.y - height(point.x, point.z)
		if step_gap <= .0:
			return (j - 1 + clearance / maxf(.00001, clearance - step_gap)) / steps
		clearance = step_gap
	return -1.


# The struck bed absorbs most of a packet's energy. A glancing blow still
# rolls loose grains forward and scours the point of contact. Deposit the
# scoured grains with the moving tail so the spray volume stays unchanged.
func _impact(at: Vector2, amount: float, span: Vector2, motion: Vector2, dry: float):
	var speed := motion.length()
	var skid := dry * smoothstep(1.4, 6.7, speed)
	var spread := not span.is_zero_approx()
	if skid < .015:
		if spread:
			pour(at, amount * .42)
			pour(at + span, amount * .29)
			pour(at - span, amount * .29)
		else:
			pour(at, amount)
		return
	var cell := Vector2i(at.round())
	var mobile := (1. - _packed(cell.x, cell.y)) * (1. - _bond(cell, pixel(cell.x, cell.y)))
	var scour := minf(.013, amount * .32 * skid) * mobile
	if scour > .0:
		add(cell, -scour)
	# Convert residual tangential speed to a stopping distance at the
	# dynamic friction of loose sand. Damp clods arrest sooner.
	var residual := speed * .19 * dry
	var steps := minf(.32, residual * residual / (2. * 9.81 * .48)) / PITCH
	var forward := motion / speed
	var run := forward * steps
	var wing := Vector2(-forward.y, forward.x)
	if wing.dot(span) < .0:
		wing = -wing
	var across := span.lerp(wing * maxf(.81, absf(span.dot(wing))), skid)
	var core := amount * (.42 if spread else 1.) * (1. - .66 * skid)
	var tail := amount * .20 * skid
	var side := (amount - core - tail) * .5
	pour(at, core)
	pour(at + run * .41 + across, side)
	pour(at + run * .41 - across, side)
	pour(at + run, tail + scour)


# In-flight volume lands where its trajectory intersects the *current* bed,
# including lips thrown up since launch. Stagger updates over four 120 Hz ticks.
func fly():
	var alive := 0
	for packet in in_flight:
		var t := clock - packet.update
		if t >= .032:
			var p := packet.pos
			var v := packet.velocity
			var dv := packet.acceleration(air) * t
			var q := p + (v + .5 * dv) * t
			packet.age += t
			var gap := q.y - height(q.x, q.z)
			var run := Vector2(q.x - p.x, q.z - p.z).length()
			var fraction := -1.
			if gap <= .0 or (v.y < 1. and gap < run * .9):
				fraction = _crossing(p, q, gap, run)
			if fraction >= 0. or packet.age >= 2.:
				if fraction < 0.:
					fraction = 1.
				var hit := p.lerp(q, fraction)
				var incident := v + dv * fraction
				var at := Vector2(hit.x, hit.z) / PITCH
				var landed := packet.amount
				var spread := packet.spread
				var skipped := false
				# A fast glancing impact skips some of the dry grains along
				# the surface. Only the retained share can fly on. Wet clumps
				# adhere and settle close to the point of impact.
				var n := normal(hit.x, hit.z, PITCH)
				var tangent := incident.slide(n)
				if not packet.bounced and packet.age < 1.85 and incident.length_squared() > 14.:
					var approach := maxf(.0, -incident.dot(n))
					var skip := .27 * smoothstep(1.8, 6.5, tangent.length()) * (1. - packet.moisture)
					if skip > .02 and approach > .35:
						skipped = true
						packet.amount *= skip
						landed -= packet.amount
						packet.bounced = true
						if packet.fineness>=0.:packet.fineness = lerpf(packet.fineness,1.,.55)
						packet.pos = Vector3(hit.x, height(hit.x, hit.z) + .018, hit.z)
						packet.velocity = tangent * .52 + n * minf(1.4, .25 + approach * .21)
						packet.update = clock
						packet.spread *= .46
				_impact(at, landed, spread, Vector2(tangent.x, tangent.z), 1. - packet.moisture)
				tossed -= landed
				if skipped:
					in_flight[alive] = packet
					alive += 1
				continue
			packet.pos = q
			packet.velocity = v + dv
			packet.update = clock
		in_flight[alive] = packet
		alive += 1
	in_flight.resize(alive)


func clear_bed():
	bed.clear()
	loose_bed.clear()
	profiles.clear()
	bed_order.clear()
	profile_order.clear()
	bed_slot = 0
	profile_slot = 0


# A repeated slump touches the same bed samples hundreds of times.
func rock(cell: Vector2i) -> float:
	var cached: float = bed.get(cell,INF)
	return cached if cached != INF else _sample_rock(cell)


func _sample_rock(cell: Vector2i) -> float:
	if bed_order.size() == 65536:
		var evicted := bed_order[bed_slot]
		bed.erase(evicted)
		loose_bed.erase(evicted)
		bed_order[bed_slot] = cell
		bed_slot = (bed_slot + 1) & 65535
	else:
		bed_order.append(cell)
	var x := cell.x * PITCH
	var z := cell.y * PITCH
	var surface := sheet(x,z)
	loose_bed[cell] = surface.y
	var h := base(x, z) + surface.x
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
	# Keep the coarser queue until the last large banks have drained.
	# Reverting early wakes adjacent cells again on the very next pass.
	busy = pending > (3000 if busy else 10600)
	budget += mini(61, pending / 14) + mini(58, maxi(0, pending - 18500) / 180)
	# Avoid repeatedly reactivating a large slope for sub-centimetre
	# movement while both riders are cutting fresh tracks at speed.
	var backlog := smoothstep(1600., 7500., pending)
	var wake_limit := .0016 + .0074 * smoothstep(1000., 6500., pending)
	# Each delayed visit represents several missed relaxation ticks. Let
	# more of a steep face fall in that time, still bounded by its excess.
	var transfer_limit := dt * (1.1 + 3.6 * backlog)
	# With no airborne soil to land, use the remaining time on the walls.
	# Resolve large slumps first and finish the last banks to millimetres.
	if in_flight.is_empty() and pending > 0:
		budget += 86 + mini(112, pending / 12)
		var settling := smoothstep(128., 1250., pending)
		transfer_limit = maxf(transfer_limit, dt * (1.1 + 2.9 * settling))
		wake_limit = maxf(wake_limit, .0025 + .003 * settling)
	elif pending > budget:
		# A spinning wheel revisits the same floor every tick. Give the
		# collapsing lips one extra block of work while a pit is active,
		# shared even when both riders are digging.
		for front in slides:
			if front.undercut:
				budget += 64
				break
	# A rail at full lock may already have made several thousand writes
	# this tick. Pay for those first and defer some bank relaxation. The
	# FIFO keeps every visit and catches up between slides. Count writes
	# rather than elapsed time so network replays make the same decision.
	if grouped and not in_flight.is_empty():
		var fresh := edits - settled_edits
		budget -= mini(budget*2/3, maxi(0, fresh-1200)/33)
	# A downhill bank can still be moving long after the tires leave.
	# Limit transfers as well as visits, even after the last grain lands.
	# Deep wet cuts need extra profile and substrate reads per edge.
	var end := mini(queue.size(), cursor + budget)
	var work := 0
	var limit := 1000000
	# A landing can briefly wake a couple of thousand cells. Keep
	# those shoulders responsive while the rear tires are crossing.
	if pending > 3000:
		limit = (440 if in_flight.is_empty() else 280) + mini(210,pending/90)
	while cursor < end and work < limit:
		var k := queue[cursor]
		cursor += 1
		avalanches.erase(k)
		# The whole 3x3 stencil usually lives on one resident patch.
		# Look up cold layers through pixel() to preserve archive ordering.
		var x := k.x & 127
		var y := k.y & 127
		var nearby: Image
		var density: Image
		if x>0 and y>0 and x<127 and y<127:
			var patch := Vector2i(k.x>>7,k.y>>7)
			nearby = tiles.get(patch)
			if nearby:
				density = packing[patch]
		var offset0 := nearby.get_pixel(x,y).r if nearby else pixel(k.x, k.y)
		# Most neighbours have the same offset in a deep furrow. Delay
		# evaluating the procedural bed until an edge can actually move.
		var h0 := INF
		var level := 0.
		var moved := false
		for dir: Vector2i in NEIGHBOURS:
			var n: Vector2i = k + dir
			var offset1 := nearby.get_pixel(x+dir.x,y+dir.y).r if nearby else pixel(n.x, n.y)
			# The underlying slope is stable. Reject pairs that cannot
			# exceed the threshold before loading their base heights.
			if absf(offset1 - offset0) < .012 + wake_limit:
				continue
			if h0 == INF:
				# A slide revisits the same bed many times. Stay on the
				# resident data for hits without changing transfer order.
				h0 = bed.get(k, INF)
				if h0 == INF:
					h0 = _sample_rock(k)
				level = h0 + offset0
			var h1: float = bed.get(n, INF)
			if h1 == INF:
				h1 = _sample_rock(n)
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
			if maxf(offset0,offset1) < -.22:
				work += 1
			var compact := density.get_pixel(donor.x & 127,donor.y & 127).r if density else _packed(donor.x, donor.y)
			if excess < wake_limit + .0042 * compact:
				continue
			var bond := _bond(donor, offset0 if diff > 0. else offset1)
			excess -= .0042 * compact + .010 * bond
			if excess < wake_limit:
				continue
			# Loose lips spill more readily than the dense, moist bed.
			var loose_rim := smoothstep(.004, .055, offset0 if diff > 0. else offset1)
			var mobile := loose_rim * (1. - compact) * (1. - bond)
			var strength := (1. - .32 * compact) * (1. - .49 * bond) * (1. + .09 * mobile)
			# Limit the thickness crossing one edge on each visit. A deep
			# undercut yields in stages instead of a single discontinuous jump
			# when a delayed part of the relaxation queue reaches the wheel.
			var flux := signf(diff) * minf(transfer_limit, excess * .405 + .00055) * strength
			add(k, -flux, 0., false)
			add(n, flux, 0., false)
			work += 1
			if not moved:
				wake(k)
				moved = true
			wake(n)
			level -= flux
			offset0 -= flux
	settled_edits = edits
	if cursor == queue.size():
		queue.clear()
		cursor = 0
	elif cursor >= 2048 and cursor > queue.size() / 2:
		queue = queue.slice(cursor)
		cursor = 0


static func moving_contact(length: float, slip: float, load_ratio: float) -> bool:
	# Discard jumps in the contact point (respawn or a discontinuous pose)
	# and sub-millimetre suspension noise at rest. Spinning in place counts.
	return load_ratio > 0. and length <= 22. and (length >= .01 or slip >= .5)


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
	if not moving_contact(length, slip, load_ratio):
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
	# The failure plane spreads beyond the tread as a loaded wheel sinks.
	# A broadside skid already spans much of that shoulder with its chord.
	var shoulder := minf(width * .20, sink * (.28 + .30 * loose)) * (1. - .56 * transverse)
	var rad := (span * .5 + shoulder) / PITCH
	# A powered tire scrapes along its buried arc. At crawling speed
	# the spinning tread repeatedly collects the banks collapsing onto it.
	# At road speed the ordinary sweep already covers the contact length.
	var loaded := drive_load * smoothstep(1.8, 9., absf(shear)) if shear * omega > 0. else 0.
	var auger := loaded * (1. - smoothstep(.25, 1.4, length))
	# A buried hub loads more of the chassis onto the surrounding
	# bank and recirculates loose fill, reducing effective tread reach.
	var lip := smoothstep(.24, .74, -offset(pos.x, pos.z)) if auger > 0. else 0.
	var patch := 1.92 + auger * maxf(0., minf(chord * .44 / PITCH, 4.35) - 1.92) * (1. - .55 * lip)
	# Project the swept contact onto the grid. A diagonal skid reaches
	# farther into a corner cell than the width or length alone.
	var margin := axis.abs() * patch + across.abs() * (rad + .61)
	var stress := clampf(pow(load_ratio, .77), .04, 2.25)
	# Loose bands between wind-compacted patches give the rut an uneven lip.
	var sorted := sin((pos.x + phase.x) * 1.97 + sin(pos.z * .45)) * sin(pos.z * 2.44 + phase.y)
	stress *= 1. + sorted * .11
	var travel := minf(1., length * .5)
	# More slip keeps cutting as the tire spins up. At high rpm the lugs
	# revisit their own loose refill and each extra revolution takes less.
	var spin := slip * dt / sqrt(1. + slip * slip / 3025.)
	var scoop := smoothstep(1.2, 18., absf(shear))
	var dwell := 1. - smoothstep(.2, 2.2, length)
	# A rolling tread squeezes a berm out to each side. Sliding cuts a
	# broader channel. A spinning tire can still excavate a packed floor.
	var slide := smoothstep(.38, 4.8, absf(lateral_slip))
	# A spinning, sliding contact tears a strip out of the shoulder.
	# Pure rolling packs the old line. A stationary buried wheel still
	# uses the auger model, which recirculates much of its own fill.
	var rake := loaded * smoothstep(.16, 1.6, length) * smoothstep(.72, 2.2, absf(lateral_slip))
	rake *= (.58 + .42 * loose) * (1. - .32 * plunge)
	var blade := (.012 + .0009 * minf(15., slip)) * travel
	blade *= (.64 + .96 * loose + .36 * slide) * (1. + .49 * plunge)
	# As the contact rolls through loose sand, a plug of grains travels
	# under the tread before spilling to the sides. A crosswise sidewall
	# already sweeps this volume into its leading bank.
	blade *= 1. + .40 * loose * (1. - slide) * (1. - plunge) * (1. - .85 * scoop)
	blade += spin * (.014 + .045 * dwell)
	# Take a thicker slice when lugs have broken the crust. Even at
	# full slip the amount removed still depends on load and footprint.
	blade += loaded * (spin * lerpf(.036, .021, auger) + travel * .013) * (.6 + .63 * loose)
	blade += rake * (travel * .042 + spin * .071)
	blade += travel * (.051 * caught + .029 * slide * transverse) * (.42 + loose)
	# The swept contact has a full pressure strip and two tapered ends
	# whose combined area equals one patch. Compensate for decreasing
	# overlap as the wheel crosses more cells per tick. A stationary dig
	# still depends on shear, and a dry loose bed yields more than crust.
	var sweep := smoothstep(.05, 1.9, length)
	var coverage := maxf(1., 1.89 * length / (length + patch))
	# A soft pocket shears below the lugs and drags extra material to
	# the downhill shoulder. Route the entire cut through the mass budget.
	var powder := smoothstep(.68,.97,loose)*(1.-smoothstep(2.6,7.,length))
	blade *= 1.+powder*(.13*slide+.19*loaded+.11*plunge)
	var bite := (.16 + .24 * loose + .11 * slide + .12 * loaded)
	blade *= lerpf(1. + .16 * auger * (1. - lip), (1. + bite) * coverage, sweep)
	# At high lateral speed a point crosses the contact patch in a few
	# milliseconds. Limit the thickness mobilised by that one sweep to the
	# buried sidewall plus a yielding shoulder. Successive passes can still
	# excavate the same spot, and a stationary burnout keeps its full bite.
	var broadside := smoothstep(6.,14.,absf(lateral_slip))
	if broadside > 0. and length > 3.:
		var bite_depth := sink + radius*(.19 + .13*plunge + .075*caught)
		var force_depth := blade * stress
		var excess := force_depth - bite_depth
		if excess > 0.:
			var crossing := smoothstep(24.,38.,length*PITCH/maxf(.0001,dt))
			blade -= crossing * broadside * excess * (excess / (.045 + excess)) / stress
	# Sample the uncut sheet under the patch once, then account for the
	# exposed depth of each lug separately. Rapid shear weakens a wet crust.
	var soils := profile(pos.x, pos.z, _fresh(pos.x, pos.z))
	var damp := 0.
	# A rolling patch packs grains together. A sliding patch first
	# remobilizes that surface. Even a stationary burnout can loosen it.
	var churn_rate := maxf(scoop, slide * .54)
	var dry := loose * (1. - .45 * soils.y) * (1. - .64 * smoothstep(1.2, 4.2, length))
	var agitation := smoothstep(.21, .92, churn_rate)
	# A skidding sidewall still compacts the front of its wedge.
	# Spinning lugs remix that wedge much more thoroughly.
	var press := travel * minf(1.6, stress) * (.55 - .15 * dry) * (1. - agitation)
	press -= agitation * minf(.43, .31 * travel + spin * 1.7) * (.65 + .35 * dry)
	blade *= 1. + dry * (.08 + .16 * agitation)
	# On a sideslip the leading sidewall carries the pressure. On a spinning
	# wheel the rising tread shears the trailing face of the hole. Resolve
	# both forces into the swept patch, even when travel is across the axle.
	var left := Vector2(forward.y, -forward.x)
	var wall := left * signf(lateral_slip)
	var engaged := slide * smoothstep(.08, .87, caught)
	var force := wall * (.57 * engaged + .23 * rake * slide) - forward * (.29 * loaded * scoop * signf(shear))
	var side_bias := force.dot(across) / rad
	var nose_bias := force.dot(axis) / (patch + length * .5)
	var skew := not force.is_zero_approx()
	# Match the 27 staggered blocks, 13 scoops, 39 close blocks or three
	# steering ribs on the meshes. Sub-cell blocks blend into a slick band.
	var teeth: int = [27, 13, 39, 0][tread_type]
	var phase_rate := teeth * PITCH / radius
	var roll := 1. - smoothstep(1., 9., slip)
	var imprint_strength := roll * (1. - smoothstep(2.48, 4.75, phase_rate))
	var wheel_phase := rotation * teeth
	var forward_roll := signf(omega)
	var depth_scale := 1. / (radius * (1. + 3. * scoop))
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
			if skew:
				var pressure := 1. + side * side_bias + (along - length * .5) * nose_bias
				profile *= clampf(pressure, .31, 1.69)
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
			# Overburden only resists the tyre within its loaded footprint.
			# Excavating a deeper line exposes fresh material under the floor.
			var resistance := 1. + used * (6. - 3.3 * scoop) / (1. + used * depth_scale)
			var wet := soils.y * .06
			if used > soils.x * .50:
				var cover := smoothstep(.012, .079, _floor_at(x, z) - used)
				var firm := smoothstep(.50 * soils.x, 1.53 * soils.x, used) * (1. - cover)
				wet += .94 * soils.y * smoothstep(.72 * soils.x, soils.x + .30, used)
				wet *= 1. - .76 * cover
				resistance += firm * (.31 + .78 * wet) * (1. - .68 * scoop)
			var amount := blade * stress * profile * lug / resistance
			damp += wet * amount
			add(Vector2i(x, z), -amount, press * profile * (.32 + .68 * lug))
			removed += amount
			balance += amount * side
	if removed < .0000001:
		return Vector3.ZERO
	damp /= removed
	var churn := maxf(scoop, (.12 + .38 * loose) * smoothstep(.63, 4.2, absf(shear)))
	churn = maxf(churn, maxf(.8 * slide, plunge))
	# A driven lug scoops a fraction of the berm into the air. Locked
	# brakes and sideways skids still build a wedge at the leading edge.
	var pickup := 0.
	if omega * shear > 0.:
		pickup = smoothstep(2.5, 9.5, absf(shear)) * (.45 + .55 * loose) * (1. - .74 * slide)
	var eject := removed * maxf(churn * (.41 + .44 * dwell), pickup * (.60 + .25 * dwell))
	# Spill along the sides on a rolling pass. Entrained sand mostly
	# leaves the pit when the tread is spinning much faster than travel.
	eject += (removed - eject) * loaded * (.32 + .27 * auger)
	# A heavy portion of the throw rolls off the shoulder immediately.
	# Build a broken windrow on the outside of the curve from that same
	# cut. The normal settling pass slumps its steep faces into the rut.
	var rolling_lip := rake > .015
	var ridge_mass := removed * rake * slide * (.22 + .13 * loose + .105 * lip)
	eject *= 1. - .29 * rake * slide
	ridge_mass = minf(ridge_mass, (removed - eject) * .8)
	var berm := removed - eject - ridge_mass
	if ridge_mass > 0.:
		var outer := across * signf(wall.dot(across))
		if outer.is_zero_approx():
			outer = wall
		var heap := b + outer * (rad + 1.8 + 1.4 * sorted + minf(4., absf(lateral_slip) * .45))
		var tail := axis * (.62 + length * .56)
		var toe := heap + outer * (1.45 + .7 * loose)
		pour(heap, ridge_mass * .47, rolling_lip)
		pour(toe - tail, ridge_mass * .34, rolling_lip)
		pour(heap - tail * 1.16, ridge_mass * .19, rolling_lip)
	# The berm sides are relative to the *path*. Project lateral slip into
	# that frame so backing up and sliding sideways load the correct bank.
	balance = clampf(
		.5 + .22 * balance / (removed * rad) + .29 * tanh(lateral_slip * .36) * left.dot(across),
		.09, .91
	)
	var shove := berm * minf(.69, .36 * caught + .16 * engaged+.22*powder*caught) * transverse * slide
	if shove > .000001:
		# Sand rolls around the ends of the buried sidewall. Give the bow
		# a parabolic pressure profile across the loaded chord. Normalise
		# by the exact sum of the midpoint samples to preserve the cut.
		var reach := maxf(rad, .5 * chord / PITCH)
		var ridge := b + wall * (.5 * width / PITCH + 1.42)
		var nose := wall * (1.34 * engaged) + axis * (.92 * transverse)
		var samples := clampi(ceili(2. * reach), 3, 18)
		var weight := .72 * engaged
		var divisor := samples - weight * (samples * samples - 1.) / (3. * samples)
		for i in samples:
			var u := 2. * (i + .5) / samples - 1.
			var edge := ridge + forward * (reach * u) + nose * (1. - u * u)
			var portion := shove * (1. - weight * u * u) / divisor
			pour(edge, portion * .63, rolling_lip)
			pour(edge + wall * 1.37, portion * .37, rolling_lip)
		berm -= shove
	var count := maxi(1, ceili(length))
	for i in count:
		var center := a.lerp(b, (i + .5) / count)
		var scatter := grains.randf_range(-.19, .36) * loose
		var spread := across * (rad + 1.18 + scatter * 2. + minf(3.8, absf(lateral_slip) * .42))
		var rows := clampi(ceili(berm / count / .128), 1, 6)
		for row in rows:
			var reach := spread + across * row * 1.15
			pour(center + reach, berm * balance / (count * rows), rolling_lip)
			pour(center - reach, berm * (1. - balance) / (count * rows), rolling_lip)
	var kick := Vector3.ZERO
	if eject > .00000001:
		var packet := Parcel.new()
		var release := grains.randf()
		var speed := minf(9., .96 + .37 * absf(shear) + .82 * slide) * lerpf(.74, 1.23, release)
		speed = lerpf(speed, minf(6.3, .82 + .14 * absf(shear)), dwell)
		# A dense core falls back near the cut. A smaller share leaves
		# nearer tread speed and carries loose sand over the low bank.
		var tip := minf(13.2, .93 + .61 * absf(shear))
		var crest := smoothstep(.63 * dwell, 1., release)
		speed = lerpf(speed, tip * lerpf(.64 - .31 * dwell, 1.24, crest), pickup)
		var side := grains.randf_range(-.195, .195) * speed + clampf(lateral_slip * .74, -5.7, 5.7)
		# Let the sidewall carry a fan of sand sideways under power.
		side += rake * clampf(lateral_slip * .87, -6., 6.) * (.46 + release)
		var velocity := left * side - forward * speed * signf(shear)
		# Deeper pits engage more of the rising back of the wheel.
		var surface := height(pos.x, pos.z)
		var buried := maxf(0., -offset(pos.x, pos.z))
		var up := (
			(.94 + speed * .56 + minf(.52, buried) * 3.05 + plunge * 2.6)
			* grains.randf_range(.78, 1.26)
		)
		# The scooped fraction must clear the lip, or it will fall back
		# into the cut. Flight and deposition still use the live terrain.
		var rim_speed := sqrt(2. * 9.81 * minf(1., buried))
		up += loaded * (.92 + .51 * rim_speed + .78 * release)
		kick = Vector3(velocity.x, up, velocity.y)
		if length > .18:
			var fling := clampf((absf(omega) * radius - absf(shear)) * .077, 0., 1.)
			kick.y += (1.77 * fling + 1.06 * slide) * (.53 + .62 * loose)
			packet.spread = across * (.68 + .66 * loose + slide) + axis * length * .36
		# Damp aggregates release in a tighter fan. Their lower drag per
		# unit volume is applied in flight. Loose dry grains spread more.
		# Shear along the outside of the tread creates a low sheet. The
		# lug tips release the faster fraction on a steeper ballistic path.
		# Reuse the sampled release so replay and remote cuts spend no RNG.
		var split:=loaded*maxf(smoothstep(.075,.24,buried),smoothstep(.15,.64,rake))
		if split>0.:
			var heel := (1.-smoothstep(.08,.54,release))*loaded
			packet.fineness = lerpf(.5,clampf(.28+.47*release+.24*loose-.28*damp,0.,1.),split)
			kick.y *= 1.-heel*.43*split
			kick += Vector3(left.x,0.,left.y)*side*(.23*heel+.16*rake)*split
		packet.moisture = damp
		kick *= 1. - .081 * damp
		packet.spread *= 1. - .52 * damp
		packet.velocity = kick
		packet.pos = Vector3(pos.x, surface + .046, pos.z)
		packet.amount = eject
		packet.update = clock
		in_flight.append(packet)
		tossed += eject
	if rake * slide > .26 and stress > .34:
		var bank_side := across * signf(wall.dot(across))
		if not bank_side.is_zero_approx():
			var reach := (rad + 1.8 + 1.4 * sorted + minf(4., absf(lateral_slip) * .45)) * PITCH
			peel_bank(Vector2(pos.x, pos.z), -bank_side, reach, rake * minf(1., stress))
	if dwell * scoop > .5 and stress > .28:
		_undercut(Vector2(pos.x, pos.z), across, width, dwell * scoop)
	if length >= .13 or slip >= 2.:
		_release(pos, width, loose, stress, absf(shear))
	shifted += removed * PITCH * PITCH
	touched += 1
	return kick
