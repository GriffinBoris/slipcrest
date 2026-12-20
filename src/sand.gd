extends RefCounted

# World XZ in metres. A fine, shared, sparse layer sits on the periodic base.
const N := 3072
const STEP := 2.0
const TILE := 128
const PITCH := 0.078125
const SPAN := TILE * PITCH
const MAX_TILES := 4096
const ZERO := 128.0 / 255.0
const DEPTH := 0.00125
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
			/ 320.0
		)
		- 96.0
	)


func pixel(i: int, j: int) -> float:
	var im: Image = tiles.get(Vector2i(i >> 7, j >> 7))
	if im == null:
		return 0.
	return (roundi(im.get_pixel(i & 127, j & 127).r * 255.) - 128) * DEPTH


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
		im = Image.create(TILE, TILE, false, Image.FORMAT_L8)
		im.fill(Color(ZERO, ZERO, ZERO))
		tiles[key] = im
	dirty[key] = true
	return im


# Sweep an oriented tread segment. Deposit two shoulders next to the rut.
# Pressure, wheelspin and sideways slip all change the cut.
func imprint(
	pos: Vector3,
	last: Vector3,
	width: float,
	load_ratio: float,
	slip: float,
	dt: float,
	rotation := 0.,
	radius := .34,
	omega := 0.
) -> void:
	var a := Vector2(last.x, last.z) / PITCH
	var b := Vector2(pos.x, pos.z) / PITCH
	var axis := b - a
	var length := axis.length()
	if length > 10. or (length < .025 and slip < 1.):
		return
	axis = axis.normalized() if length > .01 else Vector2.UP
	var rad := width * .5 / PITCH
	var margin := rad + 1.55
	var bite := minf(.85, load_ratio * .40) * minf(1., length + .08 * slip * dt / PITCH)
	var limit := (22. + minf(48., slip * 3.6)) * clampf(load_ratio, .55, 1.45)
	# Each lug follows the tyre angle. Sliding shears the impression smooth.
	var pitch := TAU * radius / (9 if width > .19 else 12)
	var tread := rotation * radius
	var slide := 1. - smoothstep(.8, 7., slip)
	var tile_key := Vector2i(1000000, 1000000)
	var im: Image
	for z in range(ceili(minf(a.y, b.y) - margin), floori(maxf(a.y, b.y) + margin) + 1):
		for x in range(ceili(minf(a.x, b.x) - margin), floori(maxf(a.x, b.x) + margin) + 1):
			var r := Vector2(x, z) - a
			var proj := r.dot(axis)
			if proj < -.66 or proj > length + .66:
				continue
			var lateral := absf(r.cross(axis))
			if lateral > margin:
				continue
			var key := Vector2i(x >> 7, z >> 7)
			if key != tile_key:
				tile_key = key
				im = get_tile(key)
			var current := im.get_pixel(x & 127, z & 127).r * 255. - 128.
			var aim := (
				-limit * (1. - smoothstep(rad * .35, rad + .31, lateral))
				+ limit * .40 * (1. - smoothstep(0., .92, absf(lateral - rad - .62)))
			)
			var arc := tread + (proj - length) * PITCH * signf(omega) - lateral * .042
			aim *= 1. + .26 * slide * cos(TAU * arc / pitch)
			var weight := bite * (1. - smoothstep(.0, .77, maxf(-proj, proj - length)))
			var change := (aim - current) * weight
			if (aim < 0 and change < 0) or (aim > 0 and change > 0):
				var val := (128. + current + change) / 255.
				im.set_pixel(x & 127, z & 127, Color(val, val, val))
	touched += 1


func support(x: float, z: float) -> Vector3:
	const D := .52
	return Vector3(base(x - D, z) - base(x + D, z), 2. * D, base(x, z - D) - base(x, z + D)).normalized()
