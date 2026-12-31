# Simulation and rendering

See [Architecture](ARCHITECTURE.md) for the source map and [Testing](TESTING.md) for verification. All prepared assets are in the checkout.

## A tick on the sand

Physics runs at 120 Hz. Each step reads controls, applies the tow if attached, advances machines in slot order, resolves contacts and updates events. The simulation samples terrain directly. Tire loading, slip, drive torque and wheel speed determine the work done on the surface. A rolling wheel can harden the floor while a spinning wheel tears material loose. Keep contact order stable across live and replayed steps.

The physical bed combines an immutable survey, a local sheet of loose material and signed edits. `GroundCache` caches clean samples. A 128 × 128 edit tile spans 5 m. Its channels store height change, compaction and the buried floor with its previous density. Compaction changes grip independently of displaced volume. Excavation can expose the packed layer again. The survey stores how much loose material lies over rock, roots and salt, and no wheel digs deeper.

`SoilGrid` works on the native channel bytes of up to 256 hot tiles. It publishes modified channels and marks seams for adjacent tiles. The solver keeps 1,024 resident tiles and compresses older edits. At 32,768 total tiles or 192 MiB of compressed data it drops the faintest of the 16 oldest archived patches, breaking ties by age. Peak absolute height change measures how much relief remains. A camera reading a cold patch leaves the solver’s eviction order and wind schedule alone.

Settlement advances the clock and wind, moves unstable banks, integrates airborne parcels and relaxes pending slopes. `GrainWorld` carries material that can fall back into the bed. What `WheelSpray` draws has no mass in the simulation. Replay records the visual samples without running a second solver.

The simulation decides when, where and how hard a tire throws, and `Spoil` decides how that ground looks: one row per soil, blended where soils meet and changed by moisture. `Size` is the one number for how large and full the plume of a ground is. Six batches draw it. The sheet is a strip per sixtieth of a second and tire. `roost.gdshaderinc` works out in closed form where its grains have flown, so nothing about them is stored or sent. Every strip of soil or mud also carries up to 190 solid pieces (`lump.gdshader`), which fly by the same rule from the tread on: a few lumps, many crumbs and even more chips, and whatever is smaller than a third of a pixel is left out. Sand has none. They write their depth in the transparent pass, because as opaque pieces they would run through the vertex shader twice, which cost twice as much. They are matte crumbs, plates of crust, stones with a tone of their own, or for sticky soil lumps drawn out into beads and strings, and they are what an eye sees close by. The sheet is the fine soil between them, thick at the tread, then torn apart in bursts, and stands for them where they are smaller than a pixel. A plume has depth, so it is drawn twice: as fins that stand along it for an eye beside it, and as a curtain across it at every third strip for an eye behind. A curtain leans back until its foot lies where the next one begins, so an eye above them sees no ground between. Every slice is a mesh surface with its own place in the drawing order. Drawn strip by strip, the order would change at each seam and the seams would show. The last surface of that mesh is the loose scatter (`scatter.gdshader`): a dozen triangles a strip, each a handful of grains, crumbs or flecks that left the strands a little faster, slower or more to the side. It loosens every outline and must not fill the gaps. In water one cluster in four does the same. Only one slice casts the shade, because all of them in every shadow map cost more than the plume. Fine sand is one body with its grain as texture. Between lumps it is a field cut off at a limit that rises as the soil spreads. Water leaves as a film and ends as drops, and `splash.gdshader` draws both from one strip, by the same rule of flight. `Air` says how much air is beaten into it, from the speed it leaves with: slow water stays a clear film, fast water is white after a moment. It then flies as clusters. A cluster is one triangle with a few hundred drops in cells. The cells grow in flight and the drops do not, so a solid white core loosens into single drops by one rule, first at its rim and its top. The film is a real surface, one for water that is pushed aside and two for the tail of a tire. It is mostly clear: blue-green where it is thick, white where its ridges mirror the sky, and it glints where they mirror the sun. A field with ridges along the flight is cut off at a limit that rises with age and height, so the film tears into holes with bright rims, then into strings, then into nothing. Fine spray and single drops take over. A stream of water swells and slackens in bursts of random length, and a strip of it lasts a thirtieth of a second. The spray is a soft patch or two a strip that face the eye, with flecks about a pixel wide and next to no haze. They leave up to three strips early or late, because one patch in every strip would stand in a row like the teeth of a comb. Every tire in water, and the nose of the frame, throws a stream to each side (`WheelSpray.Water.cs`). It has left no tread, so it rises as one wall that leans out, and a tread angle of half a turn marks it in the row. A puddle throws soil and water, each by its share, but its fans to the sides are muddy water alone. `Silt` says how brown a bed stirs up shallow water. A machine that falls into water raises a crown: rings of the same wall, twenty a second for as long as it still pushes down through the surface, higher the faster it falls and thicker the wider it is. They have a batch of their own, because they lift whole water: more single drops and no clusters. They are higher and wider to the sides of the machine, and uneven, with a few longer tongues. The hole they leave closes a moment later and throws up a column behind the machine. All of it follows from `Stirs`, so it needs no state of its own online. Clods fly, hop and lie on the CPU. Dust is a ring of soft puffs, with a second ring for the billows that hang behind a machine for up to five seconds, so hard riding cannot overwrite them. The folds in the dust belong to the air, not to a puff, so puffs join into one body. An eye that follows the machine sees the plume thinned around the way ahead, and the dust and the water before the machine itself.

Wind visits one interleaved strip per tick, with extra visits near riders on long rides. The upwind rise and curvature of the survey shelter hollows and expose crests. Below 8 m/s grains creep slowly. Stronger gusts carry material downwind according to the excess shear. Cold patches sleep until a new edit brings them back.

`StormFront` is a dust storm 1.5 to 2.6 km wide that forms over the northern sea or the dunes, wanders 3.4 km across the island at 23 m/s and falls apart, in every weather except the standing sandstorm. A new one forms every 8 minutes, the first one and a half to two and a half minutes into a ride. The seed of the ride and the number of the storm choose its place, heading, width and the bends of its track and wall. It is aimed at a spot beside the mountains, within 45 degrees of the trade wind, so that every part of the lowlands sees some and none sees most of them, and its middle keeps 1 km off the middle of the massif. Its gale, dust and travel at a point depend only on the clock, so replicas agree without extra messages. `Travel` starts at zero for each storm, so compare it across storms with `WindSince` or `Gale`. `Air` and `WindFrame` hold the steady wind. Use `AirAt`, `FlowAt` and `Veil` for anything with a position. A wind visit answers for all the gale since the last one, throws grains to both sides and leaves about a quarter of a rut near a rider.

On the beach, each tick samples up to eight 8 × 8 cell blocks. The solver uses the same wave phase as the water surface and samples intervening crests between visits. Water must cover both sides of a transfer. Short hops wear the edge of a rut and longer hops move sand across it. Wind and surf both debit the donor by the amount deposited. Lakes and streams have no wave transport.

## Two kinds of driving

`VehicleDynamics.Classic` picks one of two solvers for a machine, and **Settings → Driving** sets it while riding. The whole seam is in `Tick`. The new solver is `VehicleDynamics.Ride.cs`, with the controls, the engine, the rider and a row of numbers for each machine in `Handlings`, and `VehicleDynamics.Roll.cs`, with the tires. A machine without a row stays on the classic solver, and so does everyone online. Springs, sinking, banks of sand, water, landings and crashes are the same code in both.

A tire in the new solver has one rule. `Grip` shears the ground under the tread, ahead and sideways at once, and the further it is sheared the closer the push comes to what the load can hold. Thrown sand and the shove of a buried flank come on top. The rider has four: they shift their weight, they keep the machine upright with limited strength, they ease the front brake as far as they turn the bars, and in the air they turn the machine. `Edge`, `Swing` and `Rear` in `Handlings` belong together. More side grip in front turns tighter, but then a full stop throws the tail round unless the machine is slower to turn. `tests/driving.gd` moves every control in small steps, alone and with every other one held, and fails where the forces jump. A state, a timer or a rule for two buttons at once would show up there.

## One survey

`tools/island/shape.py` holds the landforms, `surf.py` the bars and reefs, and `bake.py` the materials, streams and tracks. Together they write `assets/island/` in under a minute. [Slipcrest Island](ISLAND.md) describes the files. North is negative Z. Use `Places.Contains` for map bounds and `Places.Get` for starts.

`Island` maps those bytes once for every world. It reads heights through a quadratic spline over the 2 m grid and everything else in straight lines between the 4 m samples. `island.gdshaderinc` reads the same bytes from global textures with the same filters, so ground, water, plants, dust and models cannot disagree. Update both when a format changes.

`Mixture` is the one table of materials. Each row holds the grip, looseness, loose depth, clay, relief and dust of a soil. The ground at a point is the mixture of the eight rows by the shares in `cover.bin`, so tires, the solver, dust and sound change together and gradually. Nothing else may ask where it is to decide how it behaves. The gold, white, rose and black sands differ only in `tint.bin`.

`TerrainField` adds what the survey is too coarse for: long swells and soft drifts in the dunes, hummocks in turf and woodland, and the stones, plates and blocks of `contact.bin`. Match its wrapping and half-texel offset in `contact.gdshaderinc`.

`Island.Light` derives the lighting from the heights while the game loads: the normal of the bed, how far it stands out from its surroundings, the open sky above it and the horizon in eight directions. Any sun can use those horizons, so the day cycle needs no bake.

Soil does not hold on a steep slope. `Island.Bare` changes the shares, the tint, the growth and the loose cover once, as the survey loads: rock shows above about 35 degrees, with scree below it. Grip, sound, plants, the map and the picture all read the result. Sand keeps its slip faces and gives way only to a wall.

A slip face stands at the angle at which sand runs. `TerrainField.Slip` marks it from the slope of the bed. The sand there lies loose all through and holds a tire with about half its grip, so a machine needs a run-up to climb one and slides down it when it crosses.

A track is worn into two ruts. The survey holds the wear in samples of four metres, far too coarse for a wheel line, so `Island.Line` stores the signed distance to the middle of the nearest track, which can be read between those samples without losing its shape. `TerrainField.Ruts` and `ruts` in `relief.gdshaderinc` turn it into the same pressed lines, crown and banks. Rock takes none.

Where lava or sandstone stands up, `TerrainField.Ledges` steps its beds out of the wall. The survey must hold only the smooth wall, because its two metres would break a ledge into pleats. `ledges` in `relief.gdshaderinc` draws the same steps. A face steeper than 1.6 to 1 that rises past the middle of a machine stops it (`TerrainField.Contact`).

`TerrainField.Base` is the height of the undisturbed ground. Wheels and cameras ask `TerrainField.Floor`, which also knows how high they are. A passage under a hill belongs there.

## Water and crossings

`Water.At(x, z, bed, seconds)` answers every question about water: the level, depth, flow and wetness over a bed. The sea, lakes and streams all go through it. Rain and floods belong there too. `Water.Level` gives the free surface alone.

`Sea` holds the tide and the waves in closed form. The tide rises and falls .9 m once in the 12 minutes of a day. `shore.bin` gives the distance to the shore and the bed that a wave has passed, `swell.bin` the share of the swell that arrives. The height of the sets follows from that share: 6 m at Blackreach, the western cliffs and the outer bars off Long Beach, about 3.5 m along the rest of that beach, under 1 m in sheltered bays, and a hand's width in the crater lagoon and on Heron Flats. `Sea.Storm`, and `sea_storm` in `surf.gdshaderinc`, add up to a third to the open coasts. They return zero until the weather supplies them. Lakes and streams stand at the levels in `water.bin`. A stream pushes on tires and frames with its flow, like any other water force, and carries their wakes along.

Mud is a film of slurry over a sticky body. The `Mires` table in `VehicleDynamics.Tires.cs` gives each vehicle the friction of a clogged tread, the bite of lugs that spin fast enough to clear, the side grip and the suction at low speed. Clay holds a steep wall in `SandSimulation.Relax`, so ruts stay open and fill below the water table.

Water pushes on every wet tire and on the frame, and one pressure does all of it. `WheelImmersion.Measure` works out how much of a casing meets the water ahead and below, and `Push` turns the speed at which it comes into a force straight through the hub. That force holds the tire back, carries it while it moves and takes its fall. So a machine wades, then plows a heap ahead of it, skims once it is fast enough for its weight and the size of its tires, and goes down as it slows. The lugs throw back only the water that the tires push along, so they never push harder than the tires and the wind hold the machine back (`Stroke`). Stock tires reach four fifths of that and paddles nearly all, so on flat water drag beats any engine: stock tires slow down little by little, paddles about hold their speed and nobody gains. Lift acts along the face of the water, which is why the way down a wave still gives speed. A casing folds under a blow at two and a half times its load at rest and the frame pushes back only while it sinks (`Ford`), so whoever comes down hard dives in at any speed and only a low, flat entry skims on. A flank that is pushed across the water brakes more than it steers, and neither rider nor springs find anything there to swing the machine against. The hub takes the lift inside `Carry`, between the spring and the bed, so the weight passes from the ground to the water a little at a time and the grip goes with it. Tires and hulls displace little, so a machine at rest stands on the bottom. Over a near bed the water is thrown aside before it presses that hard. `Free` is the share that is left, from nothing in a film of water to all of it from 60 cm on, so 5 cm cost next to nothing, a creek of 12 cm is crossed at speed in a sheet of spray and the tires keep the ground and their steering. It goes by the depth of the water and not by how far a tire reaches down, or a machine that skims over the deep would gain from it. `Stirs` leaves it out, because the water that gives way is the spray. The `Hulls` table in `VehicleDynamics.Fording.cs` holds what differs between the frames, and `tools/tow_tank.gd` prints draft, lift and drag for all of them. A machine that water carries counts as grounded, and `SeekShore` returns it to land only once it sinks. It asks `Water.Calm`, the level without waves, so a wave that passes overhead sends nobody home.

`Water.Surface` gives the speed of the water at its surface and the way that surface faces. All water forces act on the difference to that speed, and lift acts along the face, so a wave pushes a machine ashore, tips it and drags it back out without a rule of its own. White water goes faster at its top than at the bed. The part of a machine above its frame counts as an open box that a bore, or a falling lip, hits broadside (`Drench`, with the heights in `Crowns`). `Tug` adds up what the water does to a machine within about a quarter of a second. A rider without a cage lets go above `Clinging`. That is how a big wave throws a rider and a small one never does.

Every wave of the sea comes from `Swell.At`, one closed form that knows no map. It takes the way left to the shore along the path of the waves, the place along their crests, the water over the bed there and on the way (`Shoal`), the height of the sets and the shared clock. It gives the level, the share of white water, how fast the water moves toward the shore and how much faster it goes higher up. Ten seconds pass between crests and eight waves make a set, each with a height of its own, so a rider can wait for the lull and time a run through. A wave slows down and closes up over the shallows, stands up and leans, and breaks where it is about as high as the water is deep. Over a gentle bed it crumbles. Over a steep one it rears up and throws its crest ahead, and `Swell.Thrown` says where that lip hangs, how thick it is and how fast it falls. Then it runs in as a bore, climbs the sand and drains back. Crests come in a little aslant and uneven, so a break starts at one place and runs along the wave. Tires, sand, sound, picture and every rider in a room read the same crest. `swell.gdshaderinc` repeats the function and adds its slope, `surf.gdshaderinc` repeats `Sea`, and `tests/sea_match.gd` compares picture and physics on all coasts. A coast only supplies the run, the bed and the height, so a change to `tools/island/surf.py` moves the surf for everyone. No place has a switch for curling waves.

The sea has one height for every place and cannot overhang. `Breakers` therefore lays pieces of one strip along the lines in `fronts.bin`. `breaker.gdshaderinc` finds the next four crests in front of each piece from the same formula and folds the strip over them: up the face, along the hollow under the lip and around its edge. The strip carries the water material of `coastal_water.gdshaderinc`, and the ocean sinks out of the way only where the strip already covers it. The foot of a rock breaks the sea around it, but the strip runs on into the stone, and where a crest stops curling it lies down on the sea before it fades. `crash.gdshader` adds the veil that wind tears off the crest and the white water where the lip lands. Both leave the frame beyond 330 m. The sound of the surf rises with the white water that rolls near the listener (`Breaking` in `EngineSound.World.cs`).

What the water shows comes from the same forces. `VehicleDynamics.Stirs` works them out from a pose alone, for every tire and the nose of the frame, so local riders, riders in a room and replays leave the same wake. `Splash.From` turns the push into waves by their energy, a hole, foam, a sheet to each side and a jet behind lugs that slip. A tire that stands deep heaps water up and throws it steeply, one that skims throws it flat and wide, and nothing switches between the two. `WakeHistory` keeps the path of every tire at 30 marks a second for the length of a replay. `WakeField` draws it as strokes, in closed form for any time: one pass into a map of height, foam and silt around each camera, which `coastal_wakes.gdshaderinc` lends to every water surface. Waves last five seconds and foam twelve. `WheelSpray` draws the water in the air from the same `Splash`. None of it drives a tire.

## Loading and drawing

Interactive startup advances weighted steps after draws. The engine requests resources in the background, warms an isolated suspension patch and prepares the audio library. `IslandMaps` builds the survey images on workers and publishes one texture per step. `TrackAtlas` stages the edit channels. The garage draws each vehicle and start behind the cover. The first ride repeats those draws in the ride view, where antialiasing and shadow quality can differ. It also prepares weather, spray, wildlife, recovery gear, the cockpit mirror and local replay. Distant travel lets the new view settle before the cover fades.

A garage camera can jump kilometres on each keypress. While previewing, each plant population grows the nearest visible squares in slices and holds at most one extra square under each neighbouring start. Shadows share those squares. The start map keeps one survey for every pin, so moving the cursor leaves the worker running. Ride entry finishes the selected view under the cover.

`GroundMesh.clipmap` builds concentric grids around each view. The visible loop runs from level −2 through 12. The shadow loop ends at 8 and skips alternate samples. The finest visible pitch is one quarter of the simulation cell size. `Concentric` takes the width of every ring from a table, and the mesh UV carries half that width so the shader knows where a strip collapses onto the lattice of the next one. The visible mesh can skip displacement outside the projected camera footprint. The independent shadow mesh must still account for off-screen terrain. Below full render scale the sun uses two short cascades in a 2048 px shadow map. Tree crowns cover that map many times over, so its size sets most of the shadow cost in the woods. The horizon maps and canopy light take over beyond the cascades.

The mipmapped normals of `Island.Light` keep crests visible after the mesh becomes coarse. `lumps.gdshaderinc` gives open ground its depth. Weathered hollows cover loose sand, and clods cover mud, firm flats and broken banks. `tools/lumps.py` grows both height fields with their slopes and open sky. It grows the wind ripples on the hollows too, so they climb the windward side and die in the lee. Do not draw another pattern over them: anything that ignores the relief reads as a print on top of it. They move the mesh, the stones and the grass together, light the surface per pixel and shade each other along the sun, then fade out between 20 and 60 m so no pattern shows from afar. They are drawing only: tires feel `TerrainField`. The shadow mesh hangs a little below the visible one, by a gap that follows its own vertex pitch. A smaller gap prints dots and rings of false shade on flat sand. Keep ripples and grain pits faint: lit any harder they turn into dark stripes and pock marks. The distant dune shapes come from the survey.

From about ten metres on, `drifts.gdshaderinc` lays one tile of real relief on the ground at three sizes: `drifts.png` for sand and soil, `crag.png` for rock. Each size filters itself, so the ground stays sharp at any distance and nothing swells up on approach. Do not fill the middle distance with interpolated noise again: it has no edges and reads as a blurred photo. The same relief decides where one material ends and the next begins. Slopes read their tile by height and one of sixteen fixed directions. Never measure a pattern along the exact fall line in world coordinates: a kilometre from the origin a turn of one degree shears it by 17 m.

Trees, shrubs and grass are full meshes near the camera and relit cards beyond. A card blends two of eight baked views, or shows one of them per pixel when it is small, and takes the same sun and crown light as the mesh. Mesh and card swap through complementary dither patterns. `PlantBlocks` keeps the cards in fixed world squares that every view shares, and grows a few squares per frame. `Horizon` keeps large rocks, groves and shelters in view for up to two kilometres.

Plants follow the ground too. `growth` in `state.bin` sets how thickly they stand, and the shares decide which: trees on litter, tussocks on turf, scrub at the edge of the sand. Traffic keeps tracks bare.

The fixed daytime and low-sun skies use `afternoon.hdr` with the baked cloud plate. The dust preset also uses the panorama shader. Other weather uses `sky.gdshader`. Both views share the sky. The day cycle follows the simulation clock.

`dust_storm.gdshader` draws the storm over the finished scene in each view, below the interface. Each ray closes in on the boiling face, gathers the dust behind it up to the scene depth, then the low dust that runs ahead over the ground. A ray that only passes the wall gathers from where it came closest, and every step takes the mean of the dust along it, so the wall fades out and has no outline. The low dust hides the line where the wall meets the sand. It rolls in clouds, read from upright cuts that each slant their own way, or an eye that looks along the wind would see rays. It follows a coarse height map that `DesertSky.SurveyGround` makes while loading. The mesh is hidden while no storm is out. `StormGrains` adds what flies past the eye, for each view its own: 11,776 streaks, 2,560 long threads low over the ground and 88 clouds of dust on soft cards, which give way before the eye and the machine. `gale.gdshaderinc` holds the wind and the gusts that grains and clouds share. Each has its place in a room that goes with the camera and repeats, but grains and clouds stand in the world and only the wind moves them, by the clock of the ride. So they hold in a pause and are right in a replay. A streak is as long as the grain passes the eye in one exposure, and never thinner than a pixel. `storm.gdshaderinc` repeats the curves of `StormFront`, and `storm_cast` darkens the ground and plants that the wall shades. The one sun and sky dim with the dust around the local riders.

`VehicleDynamics.Grime.cs` keeps six numbers per machine: dust, mud, how damp the mud is, the height still wet, the height of the last waterline and how much of that wash still shows. They advance on simulation time and nothing in the physics reads them. `grime.gdshaderinc` draws them on every vehicle and rider material. Each part stores its transform at rest as instance uniforms, so mud and waterlines follow the whole machine across part seams. A turning part uses the lowest height it passes through. A clean surface skips the texture reads. The replay records the values with each pose.

Only dust is sent over the network. `Weather` works out the mud and water on a remote machine from the received pose and the local ground. Riders who meet later can therefore see different mud on each other. A two-player guest does the same for its own machine, because prediction repeats ticks.

## Networking and storage

A two-rider host records actual tire sweeps in solver order and sends four ticks per batch. Each tick includes the wind tile. The guest buffers gaps, validates batches and replays the decoded contacts in the same order. Prediction can smooth a displayed correction without writing that offset into the next physics step.

In larger rooms each rider drives locally. `RiderWorld` maintains peer motion, `RoomContacts` schedules contacts and `PatchRepair` reconciles quiet patches. Treat the pose, challenge, contact and camp layouts as wire formats. Room departure IDs are independent of menu positions. Retired IDs fall back to Long Beach.

`TrailArchive` stages a checked header and compressed patch blocks before replacing a save. The checkpoint includes the clock, marked starts, active grains and slides, pending slopes, random state, wind progress and any non-default weather and sea phase. Reopened camps keep the original patch keys and stream the current height and compaction to late arrivals. The old slot field remains in the file. `TrailStore` reads the archive named by a legacy profile or camp and writes subsequent saves to slot zero. A restore from an older slot must still write the current slot even if the ride has not advanced.

## Replay and sound

`ReplayHistory` keeps 12 seconds of local poses, cameras and effects. Playback interpolates transforms and selects recorded spray samples over the paused ground. Exiting restores the live scene. Best-run ghosts use separate chassis samples at 12 Hz and have no contact or scoring role.

`AudioBank` decodes the 80 shipped effects. Each vehicle has an idle, a starter and one bank of recorded pulls through the rev range. `tools/bake_engines.py` cuts the pulls into engine cycles and marks them in the low bits of the samples. `EngineVoice` plays the cycles that match the crank speed one after another, so pitch, texture and beat always come from the same moment of the same engine. Each part of the range has one take, evened to one tone colour, and two neighbouring takes play beat on beat over a third of an octave, so the sound climbs without a leap. The automatic gearbox uses second, fourth and sixth for the same reason: three long pulls. A manual rider has all six. The sound follows the crank as fast as that engine's flywheel would let it, and the idle comes up while the starter still turns. A second voice an octave below adds weight to the bigger machines, and a shut throttle dulls the tone. Tire voices follow contact material, slip and immersion. The world mix responds to wind, shoreline, trees, wildlife and machinery. Camera direction controls stereo placement.

`RideMixer` reuses a pool of 24 voices and mixes 512-frame stereo blocks for Engine, Ground, Body and World. Interface has a separate bus. Split screen pans the local mixes apart. Offline riders keep a rolling stereo sum of the four buses for replay. Network rides skip that history.

## Asset pipeline

Run from the repository root. Regeneration is optional. Make `build/` and put an empty `.gdignore` inside it before writing intermediates. Use Python 3 with NumPy and Pillow for the terrain bakes. Run `tools/godot --headless --import` after changing imported assets.

### Landscape

```sh
python3 tools/island/bake.py
```

The bake needs NumPy, Pillow and a C compiler.

| Output | Command |
|---|---|
| Woodland soil and rock | `python3 tools/loam.py`, `python3 tools/crag.py` |
| Surf and underwater light | `python3 tools/surf.py` |
| Hollows, ripples and clods | `python3 tools/lumps.py` |
| Open sand and slip faces from afar | `python3 tools/drifts.py` |
| Mud on machines and riders | `python3 tools/mud.py` |
| Ground layers and contact heights | Follow [Ground materials](#ground-materials) with C++17 and FFmpeg. |
| Coastal soil and bark | `python3 tools/ground-sources.py --coast` then `tools/godot --headless -s tools/coast_materials.gd` |
| Storm face | `python3 tools/billow.py` |
| Cloud plate | `python3 tools/vapour.py` then `tools/godot -s tools/cumulus.gd` with a renderer |

The reference ripple field is a raw RGBA stream. Preserve its dimensions when encoding.

```sh
c++ -O3 -std=c++17 tools/saltation.cpp -o build/saltation
build/saltation | ffmpeg -v error -f rawvideo -pixel_format rgba -video_size 1024x1024 -i - -frames:v 1 -y assets/sand/ripples.png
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

### The oryx

`tools/oryx.py` sculpts one closed skin and stores how far each vertex follows the neck and legs. `DesertFauna.Bend` writes the joints of each animal to a small texture, and `hide.gdshader` bends the skin. Keep the rest pose in both files the same.

```sh
blender --background --factory-startup --python-exit-code 1 -P tools/oryx.py
tools/godot --headless --import
```

### Island landmarks

Every script in `tools/landmarks` builds one landmark with the shapes in `kit.py` and writes `assets/landmarks/<name>.bin`. They need NumPy, a C compiler and the engine, but neither Blender nor a graphics card. `light.c` traces the skylight that each vertex sees, and the engine's mesh tool simplifies each part for the distance. That tool keeps every crease, so a second pass without normals makes the levels coarser than 10 cm, and `add(far=…)` takes a plainer choice of triangles by hand. `LandmarkModel` reads the file and `Landmarks` stands it on the ground. A draped part follows the ground vertex by vertex, and a placed part stands on it as a whole, so the survey can change without a new model. `scans.py` packs the material scans that `relic.gdshader` shows.

```sh
python3 tools/ground-sources.py --landmarks
python3 tools/landmarks/scans.py
python3 tools/landmarks/calloway.py
tools/godot --windowed -s tests/landmark_view.gd -- site=calloway time beach:20,42,1.7:0,0,4
```

The last command shows a landmark under the game's sky and times it. `LANDMARK_STILLS` names a folder for the pictures and `ISLAND_SURVEY` one with the baked island.

Tunnels are part of a landmark. `tunnel.py` describes each bore by stations with a floor width, a height and an arch, and lines it. `Passage` reads the same stations and answers with the floor, walls and roof that wheels, bodies and cameras meet. A point belongs to the bore or to the hill above by its height alone. A station without height is an open deck, like the jetty of the Old Saltworks. `Passage.Holes` lists where the ground has to open. `Holes` draws them as a map for the nearest landmark and only then puts a ground shader on that may discard, since such a shader costs more. Everything that asks the ground for its height passes its own height too, because a tunnel and the hill above it share the same place on the map. Without a height the answer is the ground as seen from above. What a machine runs into outside a bore is listed with `kit.solid` and `kit.rod` and lives in `LandmarkSolids`.

`arch.py` lets a natural bridge grow out of both walls of the Slot Run. It joins the bridge to the surveyed canyon as one body, and `arch.gdshader` paints it with the functions that paint the walls. So change its sandstone together with `ground.gdshader`. `whale.py` lays bones on Long Beach. `stacks.py` clads the lumps that the survey has for the sea stacks. Run `arch.py`, `stacks.py` and `lava.py` again after a change to the survey under them. Banks of sand lie with the trade wind, so `banks()` has to know the yaw of its landmark. `nature.py` builds loose pieces: broken lava, sandstone, beach rock, driftwood, weed and salt. `Strewn` spreads them by rules that read the cover, slope and height of the ground, and `weed.py` draws the straps of the weed. The colour and wetness of the ground climb the foot of every piece and landmark in `foothold.gdshaderinc`, which reads them from the survey. All choices follow from the square of the map alone, so every rider meets the same stones. `Strewn.Raise` lays out the whole island at load. `Strewn.Look` then hangs the batches around the cameras, a few per frame, because the driver draws nothing at all once some ten thousand of them exist. The line of the tide is `Strewn.Tide` and must match the number in `strewn.gdshader` and `relic.gdshader`. To look at one kind of piece, add `strew=350` to the arguments of `landmark_view.gd` and point the camera at it with `label:@log0,6,1.7,.5`: the shape, the distance, the height of the eye and the direction. `landmark_shot.gd` takes pictures in the game itself, from any point in the plan of a landmark.

### Vehicles, scenery and audio

Regenerate paint masks with `python3 tools/mx_print.py`, `python3 tools/heavy_print.py`, `python3 tools/sport_print.py` and `python3 tools/racing_kit.py`. Run Blender 5 in background mode for the relevant model. Rebuild moving shadows last so their local origins still match the rig.

```sh
for model in mx450 rider equipment motorsport heavy running_gear hardware vehicle_shadows camp; do
    blender --background --factory-startup --python-exit-code 1 -P "tools/$model.py" || exit 1
done
```

For foliage, run `blender --background --factory-startup -P tools/boughs.py`. It models every spray and draws its light, cover and normals. Reimport before running the windowed `tools/godot -s tools/stand_bake.gd`. If the bake writes plant views, pack them with `python3 tools/stands.py` and reimport the atlases.

The audio bake requires the selected private takes and `chosen.txt` in `build/eleven/takes2/`. With NumPy, SciPy and SoundFile installed, run `python3 tools/bake_audio.py` and reimport. Keep WAVs mono PCM16 at 44.1 kHz with import compression off. Long ambience and thunder use Ogg Vorbis. See [Credits](CREDITS.md).
