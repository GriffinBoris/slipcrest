# Delivery and event field notes

Slipcrest starts in the garage. Choose **Single Player → Delivery route** to enter `src/dune_light.tscn` after the update check. The district has its own workshop profile and uses the regular vehicle solver. The garage keeps ownership of the free-ride save.

## Land and motion

- The wind pass in `tools/terrain.py` moves material downwind across a periodic four-metre survey. A slope that faces the wind sheds more sand. The next crest can shelter a landing. Paired transfers and slope relaxation preserve volume before quantization. Prepared launches and surveyed sites have masks. The horizon maps are baked from the final quantized heights.
- `tools/relief.py` redistributes material across crossing deposits. Godot reads the same height channel for tire contact and the near mesh. `tools/saltation.cpp` creates the finer grains and branching ripple field with locally varying hops. The finest skin changes the near mesh and shading. It fades when cut, compacted or too small to resolve. Tire collisions use the bulk surface. This is a game approximation inspired by [USGS wind transport](https://pubs.usgs.gov/gip/deserts/eolian/) and [Durán, Claudin and Andreotti on ripple formation](https://arxiv.org/abs/1411.1959).
- The vehicle moves actual volume into airborne parcels, which fall, skip and settle. Tread shear and sideways plowing shape the spray. Smaller fractions couple more strongly to wind. Visual grains and dust add no mass. Old particles finish their flight if a peer stops reporting.
- Vegetation clusters use immutable surveyed height, shelter, grade and water proximity. The cache is keyed by world and cell. Tire compression and fresh deposits affect the individual plant in the shader. Draw caps favor nearby plants. A lighter shadow mesh shares the visible displacement shader, with distant crests covered by baked horizons. All visible terrain rings stay in place.
- The rider reads fork movement, chassis acceleration, yaw and lateral velocity on the ride clock. The knees and outside elbow brace in a bank. The head counter-rolls. Arm and leg endpoints stay on the controls and foot pegs. Repeated samples of the same tick do not advance motion. Resets discard inertia. Replay stores the solved transforms. The pack straps and pocket are attached to the jacket. The tool roll follows the MX tail. Rebuild the original Blender assets with `tools/rider.py` and `tools/mx450.py` in Blender background mode with factory startup.
- `src/simulation/terrain/TerrainField.Ground.cs` and `shaders/basin.gdshaderinc` define the same berms, jumps and rollers. `src/gameplay/BasinCircuit.cs` tests directed line crossings with interpolation. A warp cannot earn a gate. The solo pilot drives by applying only steering, braking and throttle. Active multiplayer racers can recover to their last gate.

## Wind deposits

The wheels and mesh both sample a second, independently generated bed in `assets/sand/drifts.bin` (1 MiB). The bake in `tools/drift_bed.py` transfers material over 44 steps with two wind directions. Its channels hold the signed height, two slopes and shelter mask. A crosswind and a slower bend change the locations of the deposits. The mask lets younger ridges collect in patches. The same field ships to both riders and needs no network messages.

For the fine skin, each triangle of the warped sampling grid blends three overlapping patches. Each patch has a fixed orientation, offset and scale. Height, normals, colour and shadow use the same projection. The wind ripples use the same lattice with one prevailing direction. The seed stays fixed when the camera moves. `tests/sand_repeat.gd` checks height correlations at the grain, ripple and bed tile offsets. It also rejects flat surfaces.

## Ground materials

Five Poly Haven scans supply colour, roughness, OpenGL normals, displacement and ambient occlusion. The credits give the original areas and artists. The game shares two five-layer 2048 × 2048 texture arrays between views. Each slice has independent mip levels. The two compressed arrays occupy about 53.3 MiB per GPU format with mipmaps. The editor caches ASTC and BPTC versions. The desktop exports use BPTC. The raw source JPEGs stay out of the export.

The ground mesh, gravel, sand settlement and wheels share a 256 KiB contact survey. `tools/ground-depth.cpp` filters four scans at the scale of a tread contact patch, limits steep slopes and packs signed heights at 0.375 mm per unit. `src/simulation/terrain/ContactBed.cs` and `shaders/contact.gdshaderinc` project the same two beds, worn channels, raised lips and irregular deposits. Red Basin has two winding racing lines. A longer wind deposit follows the shared dune field. Render distance changes only the visual sampling. The physics bed always uses full resolution.

Live wheel edits are additive above this foundation. The contact survey stays deterministic and out of the save file and network stream. The finest visible crust still contributes up to 12 mm of extra mesh relief which disappears under tire cuts. Loose rock meshes are visual. The tire rides the underlying aggregate without computing a collision for each pebble. Copper room generation 2 requires matching builds to keep the physics on the same ground.

To reproduce the packed data, use Python 3 with NumPy, curl, FFmpeg and a C++17 compiler from the project root. The game already contains the packed data for normal development. The two import files tell Godot how to split the layers.

```sh
python3 tools/drift_bed.py
python3 tools/ground-sources.py
c++ -std=c++17 -O3 tools/ground-pack.cpp -o build/ground/pack
build/ground/pack
mkdir -p build/depth
c++ -std=c++17 -O3 tools/ground-depth.cpp -o build/depth/bake
build/depth/bake
tools/godot --headless --import
```

## Network and persistence

The relay handles seats, invite codes and forwarding. One machine owns each vehicle. The room uses a 30 Hz pose and contact stream with separate periodic event beacons. Copper includes its build marker, setup, stage, truck distance and speed, race gate count and tag scoreboard in reserved beacon bytes. A matching pose and tuning epoch are required to allocate the first remote rig. The client smooths pose and wheel spray together while replaying the original world-space tire sweeps. Distant riders use fewer visual particles and update their rigs less often.

The organizer rules on tag contacts, cooldown and points. Every racer records gate crossings locally at 120 Hz. These are friendly games. The oldest active peer coordinates service truck speed. Losing the organizer ends the challenge. The room and terrain remain available to the other riders. A delivery stage is shared, while its animation, wildlife and individual grains are local. Catch-up and distant track sampling are bounded. This does not guarantee bitwise equality in high latency or an unlimited terrain history.

The workshop profile is a versioned JSON file limited to 4096 bytes. Values must have the expected count, integer type and range for the selected vehicle. Changes are written to a sibling temporary file before rename. The current selection, all seven setups and the best solo MX time survive a restart. No online results write a solo record.

## Reproduce locally

Run from the project root. Each check is local. No internet tests or movie recording are part of these commands.

```bash
tools/godot --headless --import
SLIPCREST_TEST_JOBS=4 tools/check
tools/godot --headless -s tests/copper_profile.gd -- --write
tools/godot --headless -s tests/copper_profile.gd -- --read
tools/godot --headless -s tests/crowd.gd
tools/godot --audio-driver Dummy --disable-vsync -s tests/terrain_arrays.gd
tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/bed_match.gd
tools/godot --audio-driver Dummy --disable-vsync -s tests/dune_light.gd
tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/copper_entry.gd
tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/copper_play.gd
mkdir -p build/depth/qa build/depth/regions
tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/sand_repeat.gd
GROUND_STILLS="$PWD/build/depth/regions" tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/sand_regions.gd
GROUND_STILLS="$PWD/build/depth/qa" tools/godot --audio-driver Dummy --disable-render-loop --fixed-fps 30 -s tests/ground_detail.gd
tools/godot --audio-driver Dummy --disable-render-loop --disable-vsync --fixed-fps 30 -s tests/ground_benchmark.gd
tools/earth-view field-stills
tools/package all
```

The room acceptance tests require the GriffLab game relay checkout and its Python requirements. Set `GAME_RELAY` to the absolute path of `games/game_relay/server.py` and `RELAY_PYTHON` to the environment's Python. Run `tools/check-copper-rooms` from a graphical session. Each suite starts its own relay on 127.0.0.1 port 18765 and stops it on exit. Use `tools/check-copper-rooms copper_online` for the three-client ride only. The ten-client run does not draw ten cameras. Measure the client separately with `tests/crowd.gd`. Real wireless conditions, a remote relay and two physical Steam Machines require separate testing.

For performance, run the ground benchmark above without other heavy work. In the packaged game, choose Single Player → Delivery route and ride through the service yard and onto the dunes. Fixed-step screenshots cannot measure graphics performance.
