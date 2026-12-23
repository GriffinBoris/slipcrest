extends RefCounted

# World XZ in metres. A fine, shared, sparse layer sits on the periodic base.
const ContactBed = preload("res://src/simulation/terrain/contact_bed.gd")
const Parks = preload("res://src/simulation/terrain/parks.gd")
const MX=preload("res://src/gameplay/basin_mx.gd")
const District = preload("res://src/simulation/terrain/district.gd")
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
const Simulation = preload("res://src/simulation/terrain/SandSimulation.cs")
var soil := Simulation.new()
var resident_limit: int:
	get: return soil.ResidentLimit
	set(value): soil.ResidentLimit = value
var archived: Dictionary = soil.Archived
var cold_bytes: int:
	get: return soil.ColdBytes
var edits: int:
	get: return soil.Edits
var pending_slopes: int:
	get: return soil.Pending
var grouped: bool:
	get: return soil.Grouped
	set(value): soil.Grouped = value
var busy: bool:
	get: return soil.Busy
	set(value): soil.Busy = value
const Parcel = preload("res://src/simulation/terrain/Parcel.cs")
var in_flight := preload("res://src/simulation/terrain/GrainWorld.cs").new()
# Set only around distant remote sweeps during a congested group ride.
var bank_only: bool:
	get: return soil.BankOnly
	set(value): soil.BankOnly = value
var tossed: float:
	get: return soil.Tossed
	set(value): soil.Tossed = value
var shifted: float:
	get: return soil.Shifted
	set(value): soil.Shifted = value
var clock: float:
	get: return soil.Clock
	set(value): soil.Clock = value
var haul: RefCounted:
	set(value):
		if haul!=value:
			haul=value
			vegetation.Clear()
			field.Survey(value)
			clear_bed()
var wind_frame: Vector4:
	get: return soil.WindFrame
var air: Vector3:
	get: return soil.Air
	set(value): soil.Air = value
const DOWNWIND := Vector3(-.357, 0., .934)
const CROSSWIND := Vector3(.934, 0., .357)
var horizon: ImageTexture
var surface: ImageTexture
var park_surface: ImageTexture
var park_light: ImageTexture
var twilight: ImageTexture
var storm := false
var tiles: Dictionary = soil.Tiles
# The signed volume and the amount of packed sand are independent. The
# same groove can have a firm floor and a loose shoulder after a slide.
var packing: Dictionary = soil.Packing
# The buried interface survives a slide or a second tire covering the rut.
# R holds the deepest covered floor below the original sheet in metres.
# G is its compaction before burial. Both are half floats. Only surface
# elevation carries volume, so re-exposing a buried layer cannot add mass.
var substrate: Dictionary = soil.Substrate
var dirty: Dictionary = soil.Dirty
var touched: int:
	get: return soil.Touched
	set(value): soil.Touched = value

# Three continuous, periodic signals bend the dune crests in two horizontal
# directions and raise the basins vertically. The launch line and staging pads
# stay fixed across seeds. Bilinear sampling matches the RGBA32F vertex sampler.
const WIND_N := 256
const TerrainField = preload("res://src/simulation/terrain/TerrainField.cs")
var field := TerrainField.new()
var vegetation := preload("res://src/world/VegetationWorld.cs").new()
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
var relief_map: ImageTexture
var flow_tex: ImageTexture
var drift_tex: ImageTexture

# The wind visits one interleaved strip of a patch at a time, independent of
# the viewport. The lag before erosion preserves crisp just-laid tread.
const FRESH_TIME := 20.
const MAX_FRONTS := 18
var blown: float:
	get: return soil.Blown
var slid: float:
	get: return soil.Slid
const Slough = preload("res://src/simulation/terrain/Slough.cs")
var slides: Array[Slough] = []
var release_time: float:
	get: return soil.ReleaseTime
	set(value): soil.ReleaseTime = value
var local_lane: int:
	get: return soil.LocalLane


func resume_wind():
	soil.ResumeWind()


func wind_near(riders: Array):
	if clock < FRESH_TIME or soil.ResidentCount < 96 or riders.is_empty():
		return
	var slots := mini(2, riders.size())
	var pos: Vector3 = riders[(local_lane + 1) % slots].p
	wind_at(Vector2i(floori(pos.x / SPAN), floori(pos.z / SPAN)), slots)


func wind_at(key: Vector2i, slots: int):
	soil.WindAt(key, slots)


func peel_bank(at: Vector2, inward: Vector2, reach: float, energy: float):
	soil.Peel(slides, clock, at, inward, reach, energy)


# Custom surfaces can override the terrain API. Only they need script
# callbacks when the numerical solver visits a previously unseen cell.
func _init(seed_value: int = 0):
	var native_surface := true
	var seen := {}
	for method in get_script().get_script_method_list():
		if method.name in [&"base", &"sheet", &"profile", &"drift", &"_fresh"]:
			if seen.has(method.name):
				native_surface = false
				break
			seen[method.name] = true
	soil.Limits(RESIDENT, MAX_TILES, MAX_COLD_BYTES)
	soil.BindSurface(field if native_surface else null)
	soil.BindContact(grains, in_flight, slides, field)
	reseed(seed_value)


func reseed(seed_value: int):
	vegetation.Clear()
	sky_offset = 0.
	slides.clear()
	release_time = 0.
	soil.Reset(get_instance_id())
	in_flight.clear()
	touched = 0
	clock = 0.
	tossed = 0.
	shifted = 0.
	weather = null
	revision += 1
	world_seed = seed_value
	grains.seed = seed_value ^ 0x3541
	folds = field.Generate(seed_value, PackedVector2Array(SHELTERS))
	phase = field.Phase
	sample_air()


# Integrated downwind and lateral travel (xy) and their derivatives (zw).
# One gust history for physics, blowing sand, tire spray and audio. Only
# simulation time advances this history, so pauses and split views agree.
# The day cycle carries a seeded gust front. Integrate its smooth ramp
# analytically so grains, sky and replay have no jump when the wind shifts.
var fronts := false
var sky_offset := 0.


func front_age(t: float) -> float:
	return Simulation.FrontAge(t, sky_offset, world_seed)


func airflow(t: float) -> Vector4:
	return soil.Airflow(t, storm, fronts, sky_offset, world_seed)


func sample_air():
	soil.SampleAir(storm, fronts, sky_offset, world_seed)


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


func texture() -> ImageTexture:
	if not surface:
		surface = ImageTexture.create_from_image(field.HeightImage())
	return surface


func park_texture() -> ImageTexture:
	if not park_surface:
		park_surface = ImageTexture.create_from_image(field.ParkImage())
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


func base(x: float, z: float) -> float:
	return field.Base(x, z)


static func park_floor(x: float, z: float) -> float:
	return TerrainField.ParkFloor(x, z)


func _dunes(x: float, z: float) -> float:
	return field.Dunes(x, z)


func pixel(i: int, j: int) -> float:
	return soil.Pixel(Vector2i(i, j))


func offset(x: float, z: float) -> float:
	return soil.Offset(x, z)


func relief_texture() -> ImageTexture:
	if not relief_map:
		var image: Image = field.ReliefImage()
		image.generate_mipmaps()
		relief_map = ImageTexture.create_from_image(image)
	return relief_map


func drift_texture() -> ImageTexture:
	if not drift_tex:
		var image: Image = field.DriftImage()
		image.generate_mipmaps()
		drift_tex = ImageTexture.create_from_image(image)
	return drift_tex


func flow_texture() -> ImageTexture:
	if not flow_tex:
		flow_tex = ImageTexture.create_from_image(field.FlowImage())
	return flow_tex


func flow_at(x: float, z: float) -> Color:
	return field.Flow(x, z)


func wind_bed(x: float, z: float) -> float:
	return field.WindBed(x, z)


func mobile_cover(x: float, z: float) -> float:
	return field.Cover(x, z)


func playa(x: float, z: float) -> float:
	return field.Playa(x, z)


# Prepared riding areas grade the natural surface using the same distance
# field as the rendering shader. All other sites use the raw wind sheet.
func sheet(x: float, z: float) -> Vector2:
	return field.Surface(x, z)


func _base_level(x: float, z: float) -> float:
	return base(x, z) + sheet(x, z).x


func height(x: float, z: float) -> float:
	return soil.Height(x, z)


func tire_height(x: float, z: float) -> float:
	return soil.TireHeight(x, z)


func _packed(i: int, j: int) -> float:
	return soil.PackedCell(Vector2i(i, j))


func packed(x: float, z: float) -> float:
	return soil.Packed(x, z)


# Broad ribbons of loose sand alternating with wind-scoured crust. Keep the
# training lines consistent. Both the pinning window and the waves wrap.
func drift(x: float, z: float) -> float:
	return field.Drift(x, z)


func _fresh(x: float, z: float) -> float:
	return _looseness(x,z,sheet(x,z).y)


func _looseness(x: float, z: float, softness: float) -> float:
	return field.Loose(x, z, softness)


func profile(x: float, z: float, fresh: float) -> Vector2:
	return field.Profile(x, z, fresh)


func _bed_profile(cell: Vector2i) -> Vector2:
	var x := cell.x * PITCH
	var z := cell.y * PITCH
	return profile(x, z, _fresh(x, z))


func _bond(cell: Vector2i, cut: float) -> float:
	return soil.Bond(cell, cut)


func buried_floor(x: float, z: float) -> float:
	return soil.BuriedFloor(x, z)


# X is available loose sand, Y is effective moisture and Z is the exposed
# consolidated fraction. A partially refilled trench can be soft under the
# tire even when it lies well below the original bed. All three quantities
# are normalized indices. No moving water or separate mass enters the grid.
func strata(x: float, z: float) -> Vector3:
	var state := contact_layers(x,z,offset(x,z))
	return Vector3(state.x,state.y,state.z)


# Keep packed material independent of humidity. A compacted racing line
# over loose fill is different from damp crust exposed by a deep slide.
func contact_layers(x: float, z: float, cut: float) -> Vector4:
	return soil.Layers(x, z, cut)


func looseness(x: float, z: float) -> float:
	return strata(x, z).x


func normal(x: float, z: float, d := .255) -> Vector3:
	return soil.Normal(x, z, d)


func patch_bytes(key: Vector2i) -> int:
	return soil.PatchBytes(key)


func encoded_patch(key: Vector2i) -> PackedByteArray:
	return soil.EncodedPatch(key)


static func images(raw: PackedByteArray) -> Array[Image]:
	return Simulation.Images(raw)


func read_patch(key: Vector2i) -> Array[Image]:
	return soil.ReadPatch(key)


# A neighbouring clipmap tile borrows the first row/column. Interior
# edits need one upload, not four. Direct image access dirties all seams.
const EDGE_X := 1
const EDGE_Y := 2
const ALL_EDGES := 7


# A direct image edit (camp import or network correction) takes ownership
# back from the managed grid. The next solve reads the updated channels.
func get_tile(key: Vector2i, edges := ALL_EDGES) -> Image:
	return soil.GetTile(key, edges)


func support(x: float, z: float) -> Vector3:
	return soil.Support(x, z)


func shadow_texture() -> ImageTexture:
	if not horizon:
		var bytes := FileAccess.get_file_as_bytes("res://assets/sand/horizon.bin")
		horizon = ImageTexture.create_from_image(
			Image.create_from_data(N, N, false, Image.FORMAT_R8, bytes)
		)
	return horizon


func wake(key: Vector2i):
	soil.Wake(key)


func add(key: Vector2i, amount: float, pressure := 0., enqueue := true):
	soil.Paint(key, amount, pressure, enqueue)


func pour(at: Vector2, amount: float, lateral := false):
	soil.Deposit(at, amount, lateral)
	soil.Flush()


func clear_bed():
	soil.ClearBed()


func _bed_height(cell: Vector2i) -> float:
	var x := cell.x * PITCH
	var z := cell.y * PITCH
	return base(x, z) + sheet(x, z).x


func rock(cell: Vector2i) -> float:
	return soil.Rock(cell)


func pending_cells() -> Array[Vector2i]:
	return soil.Snapshot()


func settle(dt: float, budget := 88):
	soil.Settle(dt, budget, storm, fronts, sky_offset, world_seed)


static func moving_contact(length: float, slip: float, load_ratio: float) -> bool:
	# Discard jumps in the contact point (respawn or a discontinuous pose)
	# and sub-millimetre suspension noise at rest. Spinning in place counts.
	return Simulation.Moving(length, slip, load_ratio)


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
	return soil.Imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega,
			heading, shear, lateral_slip, loose, plunge, caught, sink, drive_load, tread_type)
