# Simulation and rendering

## A tick on the sand

1. Godot calls `src/main.gd` at 120 Hz. A local input slot belongs to one controller ID or one keyboard layout. `src/controls.gd` normalizes the axes. Rider one and rider two may use any combination of the available devices.
2. `src/machine.gd` simulates a rigid chassis and a rotating, independently sprung contact for every wheel. The +Z axis faces forward, +X points left, +Y points up. Positions use metres, time uses seconds and mass includes the rider. Each chassis has a diagonal body-space inertia tensor. Wheel speed is in radians per second.
3. Each wheel samples elevation, softness and compaction. The sand yields in series with the suspension. Narrower tires, harder landings, wheelspin and sideways motion increase sinkage. Speed lets the tire ride higher. The drive torque falls as the driven wheels spin faster. Lateral grip builds over time and uses part of the available traction before drive and braking. The buried sidewall also pushes against the sand. A progressive damper and inelastic impulse at the travel limit absorb impacts.
4. The model, tire, motor, power and suspension indices select mass, axle geometry, traction, gearing, thrust, available power, spring rate, damping and travel. The game converts SI values at the dashboard boundary. The top speed record retains its original km/h format for older saves.
5. The semi-implicit Newton–Euler step integrates linear and angular momentum. Steering curvature decreases with speed and surface softness. The rider leans into the expected turn and follows the direction of travel. The rear brake relaxes this steering correction. Off the ground, steering, roll and pitch inputs change torque. A bumper tap trims bank and a sustained hold accelerates into a roll. A pure yaw request rotates about vertical on a pitched takeoff. Combined tricks use body axes. Horizon corrections fade out with stick input and inversion, so pitching through vertical no longer commands a spurious roll. Collisions use capsule contacts, including angular impulses for glancing hits. The rider can use assists with any vehicle. Tires use an effective contact area with load-dependent visual deflection.
6. **Assisted** applies a bounded lateral acceleration relative to the horizontal launch direction, plus forward throttle and braking. This lets you correct the landing line mid-jump without adding lift. A banked turn held over a lip keeps its steering response until a fresh turn input. **Ballistic** skips the extra forces and horizon corrections. Pitch, roll, yaw and angular damping work in both modes.
7. A slow vehicle with throttle and front brake held can spin its driven wheels in place. The rider shifts forward on release. For 1.85 seconds the contact solver helps the tyres climb out of the lip. Recovery remains available for deep holes.

## Drive, recovery and co-op

An abrupt torque request shears loose sand before it consolidates. Available power, pressure and tread set the change in grip. The contact patch transmits thrust while the rear slips. Each tick samples the rise over two metres along the heading, independent of wheelie pitch. Full throttle can access extra engine output under load. A loose climbing line sheds grip while a packed line resists shear. As speed builds, engine torque and the slip governor bring the tire back toward road speed. Brake overlap at low speed transfers braking to the front axle. The rear brake overrides that bias. The pad buzz follows loaded slip and respects the Shake setting.

Pressing A brakes the rear axle. At speed, the rider can steer into a slide. The front wheel follows the contact velocity with steering offset from the rider. Rear traction depends on slip, loading and the sand under the tire. As the slide develops, steering assistance fades and tire forces and angular damping determine the yaw rate. Drift angle is measured for scoring and display. The throttle feathers rear brake pressure during the slide. A sidewall can still catch when the chassis goes too far broadside. Chase and Wide look partway along the travel direction during a drift. Helmet follows the machine.

The drivetrain integrates engine speed separately from wheel speed. Available engine torque, inertia, axle gearing and clutch capacity bound the synchronizing impulse at each fixed tick. A shift briefly reduces drive. Changing rear wheel speed in flight applies a reaction torque to the chassis. The pressure setting changes contact area, sinkage and shoulder width. The rig applies loaded deformation in the rubber shader independently of the metal wheel.

During a stationary burnout the brake constrains horizontal motion at the front axle. Steering and rear tire shear create a yaw moment that swings the rear around that contact. Wheelbase, tire load and burial limit the rotation. Sustained tire shear in a deep cut builds resistance until the axle bogs. Movement and loaded strap tension help the wheel climb the lip. `src/tow.gd` chooses local tie points once, samples ground clearance along the span, then solves a tension-only damped spring including rotation at the pins. Slack carries no load. Tension acts on both machines and is limited to 8,200 N before the overload and extension releases. The same route drives the webbing and hardware in both cameras.

`src/rescue.gd` times a controlled pull from the first attachment. The trailer must experience strap load near the pit and cross the gate while coupled. Practice swaps in a separate terrain and stock machines. Restart, swap, crash and return to garage clean up attachment state. The camera widens around the midpoint while the pair is slow. Orbit input and higher speed return framing to the rider.

## Stunts and crashes

Pitch against the throttle to unload the front axle. Push forward while braking to transfer the load to the front. A bounded rider torque controls the rate of rise on the MX and both quads. As the center of mass passes over the rear hub, the rider loses leverage. Releasing the stick or tapping the rear brake early brings the front down. The previous fixed wheelie angle is gone. A stunt label requires the corresponding axle to unload. The rail has a longer wheelbase and stays planted.

At an impact, the machine retains its incoming velocity, angular velocity and travel direction. The chassis uses multiple tire, frame and cage contacts. The fixed-step solver applies friction and angular impulses at each contact. On the bike and quads, the rig hands the current grip, boot, shoulder and helmet positions to `src/tumble.gd`. A 17-point position-based ragdoll solves body and joint constraints six times per tick in coordinates relative to the release. Its contacts sample the current sand. The pilot becomes independent of the chassis until recovery. The camera tracks the rider, and contact speed drives bursts of grit. The rail, UTV and truck drivers stay inside their cages.

The ragdoll is a forward simulation. Rendering an existing state twice has no effect on that state. For a replay, step forward from the same release and inputs. Pause freezes the solver. A reset or the 3.8-second timer restores the seated pose and camera. The collision shapes approximate the mesh, so the rider can overlap the machine briefly.

## The landscape

`tools/terrain.py` bends asymmetric windward slopes and steeper slip faces around broad basins. Secondary ridges cross the dominant wind direction, smaller crests fill the valleys, and arcs of crescent dunes break up the open sheets. The generator blends four hand-tuned launch ramps into the starter valley and uses separate wind fields to avoid regular folds on distant faces. It limits excessive slopes across the periodic boundaries. The [National Park Service overview of dune types](https://home.nps.gov/grsa/learn/nature/dune-types.htm) illustrates the shapes that informed the design. Slipcrest uses a synthetic landscape.

The game loads this generated base and a precomputed sun horizon. Every nonzero seed bends the ridges and changes local elevations with a periodic displacement field. A 256 × 256 grid of nine frequency bands drives both CPU contacts and the shader. Near the fixed starts the warp fades out. Seed zero selects the reference landscape. `src/drops.gd` scores 672 candidate spots per seed for elevation, downhill grade, side slope and runout. The Wild Dunes spawn and the garage preview use the same point.

The base has 4,096 × 4,096 samples at 4 m intervals, quantized to 1/128 m vertically. It spans 16.384 km on each axis, with about 107 m between its highest and lowest points. `src/sand.gd` and `shaders/sand.gdshader` sample the same heights. `horizon.bin` stores occlusion along the fixed afternoon sun direction, so distant ridges can shadow entire valleys. Regenerate it together with `erg.bin` if the elevation or lighting direction changes.

Dune scale draws on [White Sands lidar measurements](https://www.mdpi.com/2072-4292/13/16/3084) and the larger relief of the [Imperial Sand Dunes](https://www.blm.gov/visit/imperial-sand-dunes). The landscape is procedural. Launch Valley has four shaped lips about 1.8–2.4 m high. The separate stunt district retains longer jumps for aerial tricks. Timed courses use a new record key so saved ghosts remain paired with the terrain they ran on.

## Loose sand

The same periodic function in `sand.gd` and `surface.gdshaderinc` creates shallow deposits and patches of softer and firmer ground. Each loaded wheel sweeps a contact patch across a shared grid. Pressure compacts the floor of a rut. Freshly deposited material covers the compacted floor and loosens it again. Wheel rotation, slip and the depth of an existing cut affect excavation.

As a tire slides across its heading the contact widens toward the chord of the buried tire. The leading sidewall pushes up a bank. The load on this bank depends on slip angle, cross speed, local softness and any existing lip ahead of the tire. Sustained load increases the resisting force and its lever arm while reducing balance assist. This can roll the vehicle far enough to trigger a crash even with the controls centered.

At low speed the powered part of the contact extends along the buried tire as the lugs scoop the sides of the pit. A deeper pit recirculates more loose material and reduces the effective reach. Cut depth depends on the balance between pickup, ejection and collapsing banks. The simulation uses the projected footprint to cover diagonal cells in a sweeping turn.

A spinning tire launches packets of displaced volume from the contact. Shear, load and burial affect how much material leaves the trench and whether it clears the rim. Powered tread carries a share beyond the immediate rut while heavier grains build a close bank. The renderer distributes fine dust and coarse grains along the swept contact between frames. Rear tire load and signed slip control the dense fan. Sideways motion casts it toward the outside of a drift. The visible effect shares a pool of 212 puffs and 940 grains per rider and adds no mass. Gravity and air drag carry them until their paths intersect the current terrain, so a newly raised bank can intercept flying material. Banks relax in eight directions based on the local slope of the base and a loose-sand repose slope of 0.655, about 33 degrees. The separate particle renderer draws airborne grit and drifting dust from tire and impact velocities. The solver queues disturbed cells for slope checks. When both riders churn up large areas it groups adjacent checks, scans all eight neighbours and ignores smaller slope changes to limit the work per tick. Tire contacts and volume transfers retain the same sample spacing. Busy slopes can take longer to settle.

Each 5 × 5 m patch stores 128 × 128 samples about 3.9 cm apart. Each sample holds a signed 32-bit height change in metres and an independent 8-bit compaction value. Repeated passes can deepen a rut. Loose banks slump back into the hole and deeper cuts resist further digging. Both riders sample that surface for suspension, grip and drag. The simulation keeps the most recent 1,024 patches active (80 MiB of raw data). Older patches are compressed losslessly. An observation from the renderer is read-only. A wheel or moving grain reactivates the full patch. The oldest archived patches expire at 32,768 combined patches or 192 MiB of compressed data. Paired transfers preserve displaced volume while patches remain resident, subject to floating-point error. The model represents one surface height per location. It does not simulate individual grains, moisture, overhangs or underground layers. Visible dust and spray illustrate the transfer.

## Weather and storage

The solver and shader share a seed-dependent map of firm and loose pockets. Shear on steep slopes can start up to 18 local moving fronts. They redistribute existing material downhill, while `src/slough.gd` draws bounded cosmetic grit and dust. A strip scheduler ages disturbed ground after 20 seconds and gives nearby tracks extra passes on larger maps. There is no elapsed weather while the game is closed.

`src/trails.gd` writes the current seed, simulation time, marked starts, unprocessed slope cells, airborne parcels and the height and compaction images. Each tile is compressed independently with Zstandard. The writer renames a completed staging file into place. Reads check lengths and block checksums before committing the terrain. The most recent eight deserts are retained. The additional header field captures active slope fronts, random generator state and the wind scheduler. A five-field header from 0.9 loads with a new wind grace period. Existing compressed records pass through into a save without recompression. Cosmetic particles and vehicle transforms are transient.

The footprint follows the rolling phase of the tire. The 27-block trail and 39-block hardpack patterns use staggered shoulders. Paddles cut 13 curved scoops per revolution on the driven tires and three steering ribs at the front. The grid filters narrow lugs and slip smears the pattern. Each displaced volume still moves into a bank or a parcel. A packed donor cell resists avalanching more than loose fill.

## Rendering and motion

Each viewport draws twelve concentric levels of terrain detail. A rolling 24 × 24 array of 5 m patches holds signed height and compaction across 120 × 120 m. A 129th sample along each edge supplies the adjacent patch for bilinear filtering. Only changed patches, borrowed edges and newly visible strips need uploads. Fine tracks fade near the window edge and reappear when revisited. World-space functions generate the mineral color, wind ripples, grain and sparkle. Nearby vertices rise and fall with the ripple field. Fine features fade with distance and steeper faces receive less wind relief. The physics solver uses the base, shallow deposits and cut heights. The finest optical grain and ripple relief are visual. Wheel pressure suppresses ripples and controls albedo and roughness even where the surface is nearly level. Neighbouring cut heights darken the base of a trench and expose the edge. The base height over a 17 m radius separates sheltered hollows from exposed crests. A daylight HDR panorama provides cloud detail and filtered reflections. A separate sun follows the terrain horizon lighting. The four shadow cascades cover 90 m in High and 66 m in Performance. The surface transitions to the terrain horizon between 36 and 75 m, avoiding shadow aliasing on distant slopes. A widened gradient hides the 4 m height grid. The close ripples use a warped triangular noise field with separate patches of calm and wind-scoured sand. The shader measures the slopes of those ripples in world space so their shading remains stable when viewed at a shallow angle.

Both cameras see the riders and their spray. The seed and fixed-step clock drive a shared gust with varying speed and a crosswind. The shader uses integrated wind travel to move wisps over the terrain in two ranges. Crest curvature affects lift, and the lee side shelters the surface. This blowing dust is a visual layer. Gusts also affect the drag on real packets of displaced sand, the rendered grit, fine tire dust and wind noise. Gusts also modulate gradual redistribution of previously disturbed sand.

`src/rig.gd` attaches the guards, wheel hardware and other accessories to the corresponding assemblies. It aligns the hubs with suspension travel and solves the arms and legs to grip and peg targets. The rider leans with the machine. `src/chase.gd` filters travel and support slope in world space, rotates the aim and boom together, checks the boom against terrain, swings out to show stationary wheelspin and eases back on release. Pausing stops the shared simulation. Turning off Shake suppresses wheel and landing vibration as well as camera shake.

## Sound

`tools/sound.py` follows exhaust harmonics in selected takes from the original motorcycle recording and resamples the takes at equal increments of crank angle. This removes acceleration and gear changes baked into the recording. The mono sample banks ship with the game. Keep them at 44.1 kHz, 16-bit PCM in the importer. The landing sound can use compression because it plays once per impact.

`src/voice.gd` decodes the banks once. Each rider streams new passages into seven Godot audio generators. Engine and exhaust splices line up on whole firing cycles. Noise sources use equal-power crossfades. Splices run in sample time, so a slower graphics frame does not change the timing of the joins. The generator queues source samples. Pitch, gain and stereo position operate downstream so changes in throttle and load reach the output immediately.

`src/sound.gd` blends idle, midrange and high RPM with a synthesized exhaust for each vehicle. The engine and exhaust follow a common firing rate. A shift reduces power briefly. Wind responds to speed and gusts. The tire scrape rises with wheel load and sinkage, and sliding grit follows wheelspin. The two riders have independent random sequences and separate stereo positions. Pausing freezes all playback, including impacts. The mixer uses its own random generators so it cannot affect the physics simulation.

## Dune Playground

The new district blends a second height grid into the original landscape. `tools/parks.py` builds the jump faces, bowl, canyon, graded strip and camp benches. Lighting uses precomputed horizon occlusion with separate twilight weights. `src/desert.gd` advances daylight, fog and direct light while riding. Dusk changes the sky reflection at most twice a second. Local headlights use the beam attenuation independent of the horizon maps.

`src/events.gd` owns the countdown, ordered gates, scores and records. The race timer starts on the first live physics tick. A signed-distance test intersects each motion segment with its next gate plane. A crossing only counts in the route direction and between the flag poles. Half-mile timing uses speed in the horizontal plane. Freestyle integrates pitch and roll in local axes and spin about vertical and waits for a stable touchdown before banking air points. A deliberate drift above eight degrees with a loaded rear tire earns Freestyle points in proportion to sideways distance. Follow the leader lets the chase rider collect each flag in a small radius, even from a different approach.

`src/replay.gd` samples the displayed nodes at up to 30 Hz after the wheels, grips, rider and crash handoff have been posed. The 12-second buffer resets at a manual recovery or launch. The replay inspector freezes physics, stores the live poses and cameras, then interpolates the saved transforms at the playback cursor. Exit restores both views. Wind, track geometry and lamp states stay at the paused instant. No second physics run is involved. Best-run ghosts only store chassis poses at 12 Hz in a separate file and do not participate in contacts or scoring.

`src/bay.gd` builds the workshop from reusable primitive meshes and materials. Showroom rigs use a level support plane. The main simulation owns chassis motion on the dunes. The steering rack, wheel compression, hub and tire transforms remain per vehicle. Turbo pressure follows revs and throttle load. The audio mixer reads that pressure from the drivetrain. Engine notes use a shared source recording with independent cylinder pulses and exhaust filtering for each machine.

## Asset pipeline

The repository contains all prepared assets. Regeneration is optional. Run these commands from the repository root with Blender 5, Python 3 with NumPy and FFmpeg available. The last group downloads the CC0 recording credited in [CREDITS.md](CREDITS.md).

```sh
python3 tools/terrain.py
python3 tools/parks.py
python3 tools/exhaust.py
blender --background --factory-startup -P tools/rider.py
blender --background --factory-startup -P tools/equipment.py
blender --background --factory-startup -P tools/motorsport.py
blender --background --factory-startup -P tools/heavy.py

mkdir -p build
touch build/.gdignore
curl -fL https://cdn.freesound.org/previews/450/450020_612689-hq.mp3 -o build/onboard.mp3
ffmpeg -y -i build/onboard.mp3 -ar 44100 -ac 1 -f f32le build/onboard.dat
python3 tools/sound.py
python3 tools/soil_sound.py
tools/check
tools/godot --audio-driver Dummy -s tests/art.gd
```

The converted vehicle GLBs have named wheels and steering assemblies. Preserve these nodes and axle origins if changing geometry. Before swapping in a new vehicle, update the geometry constants in `machine.gd` and the peg, seat and grip anchors in `rig.gd`. The generated rider uses per-part vertex occlusion and independent rigid meshes for the articulated limbs.


## MX running gear

Rebuild the extra parts with `blender --background --factory-startup -P tools/running_gear.py`. The axle nodes spin the rotors and sprocket. Calipers track the steering and suspension transforms without wheel rotation. Each chain run is aligned to the outer tangent between the countershaft and rear sprocket. Links are modeled in sections without individual link simulation. Tire pickup depends on wheel load, slip and local softness. Spin sheds grit and the body accumulates dust from wheel work during a ride.
