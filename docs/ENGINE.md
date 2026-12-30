# Simulation and rendering

See [Architecture](ARCHITECTURE.md) for the source map and [Testing](TESTING.md) for verification. All prepared assets are in the checkout.

## A tick on the sand

Physics runs at 120 Hz. Each step reads controls, applies the tow if attached, advances machines in slot order, resolves contacts and updates events. The simulation samples terrain directly. Tire loading, slip, drive torque and wheel speed determine the work done on the surface. A rolling wheel can harden the floor while a spinning wheel tears material loose. Keep contact order stable across live and replayed steps.

The physical bed combines an immutable survey, a local sheet of loose material and signed edits. `GroundCache` caches clean samples. A 128 × 128 edit tile spans 5 m. Its channels store height change, compaction and the buried floor with its previous density. Compaction changes grip independently of displaced volume. Excavation can expose the packed layer again. The canyon survey limits digging at rock, road fill and salt.

`SoilGrid` works on the native channel bytes of up to 192 hot tiles. It publishes modified channels and marks seams for adjacent tiles. The solver keeps 1,024 resident tiles and compresses older edits. At 32,768 total tiles or 192 MiB of compressed data it drops the faintest of the 16 oldest archived patches, breaking ties by age. Peak absolute height change measures how much relief remains. A camera reading a cold patch leaves the solver’s eviction order and wind schedule alone.

Settlement advances the clock and wind, moves unstable banks, integrates airborne parcels and relaxes pending slopes. `GrainWorld` carries material that can fall back into the bed. The finer spray drawn by `WheelSpray` has no mass in the simulation. Its short bursts share one ring of puffs, and the billows that hang behind a machine for up to five seconds have their own, so hard riding cannot overwrite them. Replay records the visual samples without running a second solver.

Wind visits one interleaved strip per tick, with extra visits near riders on long rides. The upwind rise and curvature of the survey shelter hollows and expose crests. Below 8 m/s grains creep slowly. Stronger gusts carry material downwind according to the excess shear. Cold patches sleep until a new edit brings them back.

`StormFront` moves a dust storm down the wind at 23 m/s, once every 12 minutes, in every weather except the standing sandstorm. The first one passes the centre of the map two and a half to four minutes into a ride. Its gale, dust and travel at a point depend only on the clock, so replicas agree without extra messages. `Air` and `WindFrame` hold the steady wind. Use `AirAt`, `FlowAt` and `Veil` for anything with a position. A wind visit answers for all the gale since the last one, throws grains to both sides and leaves about a quarter of a rut near a rider.

On the beach, each tick samples up to eight 8 × 8 cell blocks. The solver uses the same wave phase as the water surface and samples intervening crests between visits. Water must cover both sides of a transfer. Short hops wear the edge of a rut and longer hops move sand across it. Wind and surf both debit the donor by the amount deposited. Standing water in Heron Wash has no wave transport.

## One survey

`tools/layout.py` places river, plateaus, salt pans and trails. The three bakes use the same coordinates. North is negative Z. The addressable periodic dune field extends beyond the playable map. Use `Places.Contains` for map bounds and `Places.Get` for starts.

| Data in `assets/sand/` | What the readers do |
|---|---|
| `erg.bin` | Bilinearly sample the 4096 × 4096 base at 4 m intervals. Decode unsigned height as raw / 128 − 128 m. The bake preserves the prepared lanes in `tools/launch_valley.npy`. |
| `horizon.bin`, `twilight.bin` | Supply distant shadows for the fixed sun directions. The sun and moon stand north-east, over the sea, so slip faces and canyon walls catch raking light. After changing `DesertSky.Ray`, bake `terrain.py`, `sundial.py` and `coast.py` again. |
| `sundial.bin`, `sundial_light.bin` | Add the canyon height difference at 2 m spacing. The layer map holds two horizons, rock exposure and trail proximity. `subgrade.bin` constrains cuts into graded roads. |
| `slickrock.bin` | Replace the bed over 512 × 512 m at 0.25 m spacing, where a wheel has to feel ledges and cracks. Each sample holds the height change in 1/512 m less 64, the share of bare rock, and the height of a boulder in 1/64 m. The ground mesh leaves boulders out, since they are models. |
| `boulders.bin` | Place those models: shape, position, yaw and size. |
| `trails.bin` | Supply the centerlines used by route timing, map profiles and roadside markers. Stations measure horizontal distance. |
| `coast.bin`, `coast_light.bin` | Read absolute height as raw / 256 − 96 m. The layer map carries lighting, material and signed shoreline distance. Blend with the inland bed between Z = −1960 and −1536 m. |
| `windfield.bin`, `relief.bin`, `loam.bin` | Vary the deposit, softness and woodland floor at smaller scales. `relief.bin` holds one height byte per cell. The shader moves the mesh with it and does not light it, because its lobes read as giant ripples from a distance. |
| `contact.bin` | Hold tire-scale relief for gravel, crust and scree, three bytes per cell at 0.375 mm per unit. Match the wrapping and half-texel offset in `contact.gdshaderinc`. |

`TerrainField.RegionHeightImage` and `RegionLayersImage` append four coastal strips below the canyon rows. The GPU reads them as `region_height` and `region_layers`. Keep the region-specific decoding in `surface.gdshaderinc` consistent with `TerrainField.Sundial.cs` and `Coast.cs`. The two regions use different height scales.

Every ride uses this one survey. `TerrainField.District` grades the service yard, the ore yard and the Six Pack jumps into it, and `base` in `surface.gdshaderinc` repeats the same shapes.

## Water and crossings

`Wash.Sample` measures water above the edited bed at Heron Wash. `TerrainField.Flooded` controls both wet contact and presentation. Local rides flood the wash. Release network sessions use a dry wash. A compatible loopback relay can exercise wet rooms in Debug. The sea and coastal creek have their own water model in either case.

Mud is a film of slurry over a sticky body. The `Mires` table in `VehicleDynamics.Tires.cs` gives each vehicle the friction of a clogged tread, the bite of lugs that spin fast enough to clear, the side grip and the suction at low speed. Clay holds a steep wall in `SandSimulation.Relax`, so ruts stay open and fill below the water table.

Water pushes on every wet tire and on the frame. `WheelImmersion.Push` turns speed into pressure under the sloping tread, so a fast machine rides on the surface and settles as it slows. Spinning driven wheels add thrust. The `Skims` table in `VehicleDynamics.Fording.cs` sets this for each vehicle. A machine that water carries counts as grounded, and `SeekShore` returns it to land only once it sinks. `WakeHistory` records tires and bows on physics ticks. `WakeField` reconstructs waves for four seconds and the foam trail for eight, for the cameras and replay. Waves drawn on the GPU never drive a tire. `HeronRun` tests directed gate crossings and remembers the ford or bank separately for each rider.

## Loading and drawing

Interactive startup advances weighted steps after draws. The engine requests resources in the background, warms an isolated suspension patch and prepares the audio library. `Sand.Prepare` builds survey images on workers and publishes textures in separate steps. `TrackAtlas` stages the edit channels. The garage and first ride draw behind the cover. The first use of an additional view prepares representative coast, forest, wash, weather and effect passes. Local replay also warms its camera. Distant travel lets the new view settle before the cover fades.

`GroundMesh.clipmap` builds concentric grids around each view. The visible loop runs from level −2 through 12. The shadow loop ends at 8 and skips alternate samples. The finest visible pitch is one quarter of the simulation cell size. `Concentric` takes the width of every ring from a table, and the mesh UV carries half that width so the shader knows where a strip collapses onto the lattice of the next one. The visible mesh can skip displacement outside the projected camera footprint. The independent shadow mesh must still account for off-screen terrain. Below full render scale the sun uses two short cascades in a 2048 px shadow map. Tree crowns cover that map many times over, so its size sets most of the shadow cost in the woods. Baked horizons and canopy light take over beyond the cascades.

`TerrainField.GradeImage` samples the finished base at 2 m intervals, estimates slopes and bounds the contrast around a brink by nearby grades. The mipmapped RG8 texture supplies distant normals in the vertex shader. It keeps crests visible after the mesh becomes coarse. `lumps.gdshaderinc` gives open ground its depth. Weathered hollows cover loose sand, and clods cover mud, firm flats and broken banks. `tools/lumps.py` grows both height fields with their slopes and open sky. It grows the wind ripples on the hollows too, so they climb the windward side and die in the lee. Do not draw another pattern over them: anything that ignores the relief reads as a print on top of it. They move the mesh, the stones and the grass together, light the surface per pixel and shade each other along the sun, then fade out between 20 and 60 m so no pattern shows from afar. They are drawing only: tires still feel `TerrainField`. The shadow mesh hangs a little below the visible one, by a gap that follows its own vertex pitch. A smaller gap prints dots and rings of false shade on flat sand. Keep ripples and grain pits faint: lit any harder they turn into dark stripes and pock marks. The distant dune shapes come from the survey.

Trees, shrubs and grass are full meshes near the camera and relit cards beyond. A card blends two of eight baked views, or shows one of them per pixel when it is small, and takes the same sun and crown light as the mesh. Mesh and card swap through complementary dither patterns. `PlantBlocks` keeps the cards in fixed world squares that every view shares, and grows a few squares per frame. `Horizon` keeps large rocks, groves and shelters in view for up to two kilometres.

Desert plants follow the ground. `assets/sand/runoff.bin` marks where water gathers, where talus lies below a cliff and where moving sand stays bare. Shrubs group along dry streams, below the mesas and in the hollows between dunes.

The fixed daytime and low-sun skies use `afternoon.hdr` with the baked cloud plate and distant range profile. The dust preset also uses the panorama shader. Other weather uses `sky.gdshader`. Both views share the sky. The day cycle follows the simulation clock.

`dust_storm.gdshader` draws the storm over the finished scene in each view, below the interface. Each ray closes in on the boiling face, then gathers dust behind it up to the scene depth. The mesh is hidden while no storm is out. `storm.gdshaderinc` repeats the curves of `StormFront`, and `storm_cast` darkens the ground, plants and cliffs that the wall shades. The one sun and sky dim with the dust around the local riders.

`VehicleDynamics.Grime.cs` keeps six numbers per machine: dust, mud, how damp the mud is, the height still wet, the height of the last waterline and how much of that wash still shows. They advance on simulation time and nothing in the physics reads them. `grime.gdshaderinc` draws them on every vehicle and rider material. Each part stores its transform at rest as instance uniforms, so mud and waterlines follow the whole machine across part seams. A turning part uses the lowest height it passes through. A clean surface skips the texture reads. The replay records the values with each pose.

Only dust is sent over the network. `Weather` works out the mud and water on a remote machine from the received pose and the local ground. Riders who meet later can therefore see different mud on each other. A two-player guest does the same for its own machine, because prediction repeats ticks.

## Networking and storage

A two-rider host records actual tire sweeps in solver order and sends four ticks per batch. Each tick includes the wind tile. The guest buffers gaps, validates batches and replays the decoded contacts in the same order. Prediction can smooth a displayed correction without writing that offset into the next physics step.

In larger rooms each rider drives locally. `RiderWorld` maintains peer motion, `RoomContacts` schedules contacts and `PatchRepair` reconciles quiet patches. Treat the pose, challenge, contact and camp layouts as wire formats. Room departure IDs are independent of menu positions. Retired IDs fall back to Launch Valley.

`TrailArchive` stages a checked header and compressed patch blocks before replacing a save. The checkpoint includes the clock, marked starts, active grains and slides, pending slopes, random state, wind progress and any non-default weather and sea phase. Reopened camps keep the original patch keys and stream the current height and compaction to late arrivals. The old slot field remains in the file. `TrailStore` reads the archive named by a legacy profile or camp and writes subsequent saves to slot zero. A restore from an older slot must still write the current slot even if the ride has not advanced.

## Replay and sound

`ReplayHistory` keeps 12 seconds of local poses, cameras and effects. Playback interpolates transforms and selects recorded spray samples over the paused ground. Exiting restores the live scene. Best-run ghosts use separate chassis samples at 12 Hz and have no contact or scoring role.

`AudioBank` decodes the 116 shipped effects. Each vehicle has five loaded exhaust bands, overrun, intake and a starter. The engine blends bands with crank speed and load. Tire voices follow contact material, slip and immersion. The world mix responds to wind, shoreline, trees, wildlife and machinery. Camera direction controls stereo placement.

`RideMixer` reuses a pool of 24 voices and mixes 512-frame stereo blocks for Engine, Ground, Body and World. Interface has a separate bus. Split screen pans the local mixes apart. Offline riders keep a rolling stereo sum of the four buses for replay. Network rides skip that history.

## Asset pipeline

Run from the repository root. Regeneration is optional. Make `build/` and put an empty `.gdignore` inside it before writing intermediates. Use Python 3 with NumPy and Pillow for the terrain bakes. Run `tools/godot --headless --import` after changing imported assets.

### Landscape

After a layout change, run the following in order. Sundial reads the quantized base. The fitted cliff geometry and its ground mask depend on the coastal bed.

```sh
python3 tools/terrain.py
python3 tools/sundial.py
python3 tools/slickrock.py
python3 tools/trail_boards.py
python3 tools/coast.py
```

For the headlands, prepare the scan intermediates once with the [cliff recipe](TESTING.md#headlands-and-beach-clearance). After a coast change, run `python3 tools/fit_bluffs.py` and then `python3 tools/cliff_foot.py`.

| Output | Command |
|---|---|
| Loose relief and wind controls | `python3 tools/relief.py`, `python3 tools/windfield.py` |
| Woodland soil and rock | `python3 tools/loam.py`, `python3 tools/crag.py` |
| Surf and underwater light | `python3 tools/surf.py` |
| Hollows, ripples and clods | `python3 tools/lumps.py` |
| Mud on machines and riders | `python3 tools/mud.py` |
| Ground layers and contact heights | Follow [Ground materials](#ground-materials) with C++17 and FFmpeg. |
| Coastal soil and bark | `python3 tools/ground-sources.py --coast` then `tools/godot --headless -s tools/coast_materials.gd` |
| Storm face | `python3 tools/billow.py` |
| Cloud plate | `python3 tools/vapour.py` then `tools/godot -s tools/cumulus.gd` with a renderer |

The reference ripple field and distant ranges are raw RGBA streams. Preserve their dimensions when encoding.

```sh
c++ -O3 -std=c++17 tools/saltation.cpp -o build/saltation
build/saltation | ffmpeg -v error -f rawvideo -pixel_format rgba -video_size 1024x1024 -i - -frames:v 1 -y assets/sand/ripples.png
c++ -O3 -std=c++17 tools/ranges.cpp -o build/ranges
build/ranges | ffmpeg -v error -f rawvideo -pixel_format rgba -video_size 8192x384 -i - -frames:v 1 -y assets/sky/ranges.png
```

### Ground materials

Four Poly Haven scans supply the gravel, crust, scree and cliff layers of `aggregate.png` and `relief.png`. Each file stacks four 2048 × 2048 slices, and the import file tells Godot how to split them. `tools/ground-depth.cpp` filters the first three height planes at the scale of a tread contact patch, limits steep slopes and writes `contact.bin`. The ground mesh, gravel, sand settlement and wheels all read it.

```sh
python3 tools/ground-sources.py
mkdir -p build/ground build/depth
c++ -std=c++17 -O3 tools/ground-pack.cpp -o build/ground/pack && build/ground/pack
c++ -std=c++17 -O3 tools/ground-depth.cpp -o build/depth/bake && build/depth/bake
tools/godot --headless --import
```

### Slickrock

A `Slab` is a square of fine ground. The CPU survey, the ground shader and the wheels read the same samples, so what is drawn is what is felt. `tools/slabs.py` holds what any slab needs: axes, noise, boulder rasters, the file format and the ridge light. `tools/slickrock.py` shapes one mesa with it. Domes, beds, joints, fins, potholes and the garden are lists at the top of that file. Pass `--proof plan.png` for a shaded plan.

To add a slab, write its data with `slabs.write`, append it to `Slab.All` and add its corner to `slab_uv()` in `surface.gdshaderinc`. Cells steeper than 1.6 to 1 that rise past the middle of a machine act as walls. `slickrock.gdshaderinc` colours the deck and `boulder.gdshader` uses the same beds. Bare rock sets grip, digging and plants through `TerrainField.Sundial`.

### Buildings and the oryx

`tools/town.py` builds every shop, sign, ore tower and jump board with a light form for the distance. It bakes occlusion into the vertex colours, and `siding.gdshader` picks one of four scans by the kind stored in UV2. Panes and drifts are surfaces of their own, named after the shader that draws them. `tools/town_print.py` packs those scans and paints the signs. Both read the sign layout from `tools/town_layout.py`. When a building moves or changes size, update its solid in `District.cs`.

`tools/oryx.py` sculpts one closed skin and stores how far each vertex follows the neck and legs. `DesertFauna.Bend` writes the joints of each animal to a small texture, and `hide.gdshader` bends the skin. Keep the rest pose in both files the same.

```sh
python3 tools/ground-sources.py --town
python3 tools/town_print.py
blender --background --factory-startup --python-exit-code 1 -P tools/town.py
blender --background --factory-startup --python-exit-code 1 -P tools/oryx.py
tools/godot --headless --import
```

### Island landmarks

Every script in `tools/landmarks` builds one landmark with the shapes in `kit.py` and writes `assets/landmarks/<name>.bin`. They need NumPy, a C compiler and the engine, but neither Blender nor a graphics card. `light.c` traces the skylight that each vertex sees, and the engine's mesh tool simplifies each part for the distance. `LandmarkModel` reads the file and `Landmarks` stands it on the ground. A draped part follows the ground vertex by vertex, and a placed part stands on it as a whole, so the survey can change without a new model. `scans.py` packs the material scans that `relic.gdshader` shows.

```sh
python3 tools/ground-sources.py --landmarks
python3 tools/landmarks/scans.py
python3 tools/landmarks/calloway.py
tools/godot --windowed -s tests/landmark_view.gd -- site=calloway time beach:20,42,1.7:0,0,4
```

The last command shows a landmark under the game's sky and times it. `LANDMARK_STILLS` names a folder for the pictures and `ISLAND_SURVEY` one with the baked island.

Tunnels are part of a landmark. `tunnel.py` describes each bore by stations with a floor width, a height and an arch, and lines it. `Passage` reads the same stations and answers with the floor, walls and roof that wheels, bodies and cameras meet. A point belongs to the bore or to the hill above by its height alone. A station without height is an open deck, like the jetty of the Old Saltworks. `Passage.Holes` lists where the ground has to open, and `hole()` in `tests/landmark_ground.gdshader` cuts the same shape. What a machine runs into outside a bore is listed with `kit.solid` and `kit.rod` and lives in `LandmarkSolids`.

`arch.py` hangs a natural bridge across one of the slots and `whale.py` lays bones on Long Beach. `stacks.py` clads the lumps that the survey has for the sea stacks, so run it again after a change to the survey. `nature.py` builds loose pieces: broken lava, sandstone, beach rock, driftwood, weed and salt. `Strewn` spreads them by rules that read the cover, slope and height of the ground, and `weed.py` draws the straps of the weed. Each piece brings the colour and wetness of its ground, which climb its foot in `strewn.gdshader`. All choices follow from the square of the map alone, so every rider meets the same stones. `Strewn.Raise` lays out the whole island at load. `Strewn.Look` then hangs the batches around the cameras, a few per frame, because the driver draws nothing at all once some ten thousand of them exist. The line of the tide is `Strewn.Tide` and must match the number in `strewn.gdshader` and `relic.gdshader`. To look at one kind of piece, add `strew=350` to the arguments of `landmark_view.gd` and point the camera at it with `label:@log0,6,1.7,.5`: the shape, the distance, the height of the eye and the direction.

### Vehicles, scenery and audio

Regenerate paint masks with `python3 tools/mx_print.py`, `python3 tools/heavy_print.py`, `python3 tools/sport_print.py` and `python3 tools/racing_kit.py`. Run Blender 5 in background mode for the relevant model. Rebuild moving shadows last so their local origins still match the rig.

```sh
for model in mx450 rider equipment motorsport heavy running_gear hardware vehicle_shadows landforms camp; do
    blender --background --factory-startup --python-exit-code 1 -P "tools/$model.py" || exit 1
done
```

For foliage, run `blender --background --factory-startup -P tools/boughs.py`. It models every spray and draws its light, cover and normals. Reimport before running the windowed `tools/godot -s tools/stand_bake.gd`. If the bake writes plant views, pack them with `python3 tools/stands.py` and reimport the atlases.

After a change of the terrain, rebuild the runoff map with `tools/godot --headless -s tools/runoff.gd && python3 tools/runoff.py`.

The audio bake requires the selected private takes and `chosen.txt` in `build/eleven/takes2/`. With NumPy, SciPy and SoundFile installed, run `python3 tools/bake_audio.py` and reimport. Keep WAVs mono PCM16 at 44.1 kHz with import compression off. Long ambience and thunder use Ogg Vorbis. See [Credits](CREDITS.md).
