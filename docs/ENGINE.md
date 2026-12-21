# Simulation and rendering

## A tick on the sand

1. Godot calls `src/main.gd` at 120 Hz. A local input slot belongs to one controller ID or one keyboard layout. `src/controls.gd` normalizes the axes. Rider one and rider two may use any combination of the available devices.
2. `src/machine.gd` simulates a rigid chassis and a rotating, independently sprung contact for every wheel. The +Z axis faces forward, +X points left, +Y points up. Positions use metres, time uses seconds and mass includes the rider. Each chassis has a diagonal body-space inertia tensor. Wheel speed is in radians per second.
3. Each wheel samples the shared base plus sand displacement. Forces include speed-dependent engine thrust, wheel torque, braking, rolling resistance, drag, suspension, and a combined longitudinal and lateral grip limit. Ruts alter traction, drag and the contact normal. A progressive damper and inelastic impulse at the travel limit absorb impacts.
4. The model, tire, motor, power and suspension indices select mass, axle geometry, traction, gearing, thrust, available power, spring rate, damping and travel. The game converts SI values at the dashboard boundary. The top speed record retains its original km/h format for older saves.
5. The semi-implicit Newton–Euler step integrates linear and angular momentum. Rider assist balances the bike at low speeds and banks it through turns. Off the ground, steering, roll and pitch inputs change torque. Releasing the controls helps the rider level for landing. Collisions use capsule contacts, including angular impulses for glancing hits. These are tuned dynamics with assists. There is no manufacturer telemetry, detailed clutch or flexible tyre carcass model.
6. **Assisted** applies a bounded lateral acceleration relative to the horizontal launch direction, plus forward throttle and braking. This lets you correct the landing line mid-jump without adding lift. **Ballistic** skips those forces. Pitch, roll, yaw and angular damping work in both modes.
7. A slow vehicle with throttle and front brake held can spin its driven wheels in place. The rider shifts forward on release. For 1.85 seconds the contact solver helps the tyres climb out of the lip. Recovery remains available for deep holes.

## Stunts and crashes

Pitch against the throttle to unload the front axle. Push forward while braking to transfer the load to the front. Ground-relative torque assists balance the MX and both quads. A stunt label requires the corresponding axle to unload. The rail has a longer wheelbase and stays planted.

At an impact, the machine retains its incoming velocity, angular velocity and travel direction. The chassis uses multiple tire, frame and cage contacts. The fixed-step solver applies friction and angular impulses at each contact. On the bike and quads, the rig hands the current grip, boot, shoulder and helmet positions to `src/tumble.gd`. A 17-point position-based ragdoll solves body and joint constraints six times per tick in coordinates relative to the release. Its contacts sample the current sand. The pilot becomes independent of the chassis until recovery. The camera tracks the rider, and contact speed drives bursts of grit. The rail driver stays inside the cage.

The ragdoll is a forward simulation. Rendering an existing state twice has no effect on that state. For a replay, step forward from the same release and inputs. Pause freezes the solver. A reset or the 3.8-second timer restores the seated pose and camera. The collision shapes approximate the mesh, so the rider can overlap the machine briefly.

## The landscape

`tools/terrain.py` bends asymmetric windward slopes and steeper slip faces around broad basins. Secondary ridges cross the dominant wind direction, smaller crests fill the valleys, and arcs of crescent dunes break up the open sheets. The generator blends four hand-tuned launch ramps into the starter valley and uses separate wind fields to avoid regular folds on distant faces. It limits excessive slopes across the periodic boundaries. The [National Park Service overview of dune types](https://home.nps.gov/grsa/learn/nature/dune-types.htm) illustrates the shapes that informed the design. Slipcrest uses a synthetic landscape.

The game loads this generated base and a precomputed sun horizon. Every nonzero seed bends the ridges and changes local elevations with a periodic displacement field. A 256 × 256 grid of nine frequency bands drives both CPU contacts and the shader. Near the fixed starts the warp fades out. Seed zero selects the reference landscape. `src/drops.gd` scores 672 candidate spots per seed for elevation, downhill grade, side slope and runout. The Wild Dunes spawn and the garage preview use the same point.

The base has 4,096 × 4,096 samples at 4 m intervals, quantized to 1/128 m vertically. It spans 16.384 km on each axis, with about 376 m between its highest and lowest points. `src/sand.gd` and `shaders/sand.gdshader` sample the same heights. `horizon.bin` stores occlusion along the fixed afternoon sun direction, so distant ridges can shadow entire valleys. Regenerate it together with `erg.bin` if the elevation or lighting direction changes.

## Loose sand

Each loaded wheel sweeps a contact patch across a shared grid. Pressure, wheel rotation, slip and the depth of an existing cut affect excavation. Sliding pushes more sand toward one shoulder. A spinning tire launches packets of displaced volume from the contact. Gravity and air drag carry them until their paths intersect the current terrain, so a newly raised bank can intercept flying material. Banks relax in eight directions based on the local slope of the base and a loose-sand repose slope of 0.655, about 33 degrees. The separate particle renderer draws airborne grit and drifting dust from tire and impact velocities. The solver tracks disturbed cells and increases its per-tick budget when many are moving. Changes on busy slopes can take several ticks to settle.

Each 10 × 10 m patch stores 128 × 128 signed 32-bit heights in metres, about 7.8 cm apart. Repeated passes can deepen a rut. Loose banks slump back into the hole and deeper cuts resist further digging. Both riders sample that surface for suspension, grip and drag. The session keeps up to 2,048 modified patches, or 128 MiB of raw heights. The oldest allocated patches expire first. Paired transfers preserve displaced volume while patches remain resident, subject to floating-point error. The model represents one surface height per location. It does not simulate individual grains, moisture, overhangs or underground layers. Visible dust and spray illustrate the transfer.

## Rendering and motion

Each viewport draws eleven concentric levels of terrain detail. A local 80 × 80 m displacement texture is refreshed from the shared data. Fine tracks fade near its edge and reappear when revisited. World-space functions generate the mineral color, wind ripples, grain and sparkle. Nearby vertices rise and fall with the ripple field. Fine features fade with distance and steeper faces receive less wind relief. The physics solver uses base and cut heights. The finest optical grain and ripple relief are visual. Tyres flatten the wind pattern and expose darker sand. The four shadow cascades cover 90 m in High and 66 m in Performance. The surface transitions to the terrain horizon between 36 and 75 m, avoiding shadow aliasing on distant slopes. A widened gradient hides the 4 m height grid. The close ripples use a warped triangular noise field with separate patches of calm and wind-scoured sand. The shader measures the slopes of those ripples in world space so their shading remains stable when viewed at a shallow angle.

Both cameras see the riders and their spray. The seed and fixed-step clock drive a shared gust with varying speed and a crosswind. The shader uses integrated wind travel to move wisps over the terrain in two ranges. Crest curvature affects lift, and the lee side shelters the surface. This blowing dust is a visual layer. Gusts also affect the drag on real packets of displaced sand, the rendered grit, fine tire dust and wind noise. They leave resting sand and parked vehicles in place.

`src/rig.gd` attaches the guards, wheel hardware and other accessories to the corresponding assemblies. It aligns the hubs with suspension travel and solves the arms and legs to grip and peg targets. The rider leans with the machine. `src/chase.gd` checks the boom against terrain, swings out to show stationary wheelspin and eases back on release. Pausing stops the shared simulation. Turning off Shake suppresses landing vibration and camera shake.

## Sound

`src/sound.gd` crossfades three engine recordings cut from one source, changes pitch with drivetrain RPM, and reduces engine load during shifts and jumps. Each powertrain layers a synthesized exhaust pulse train over the recording. Cylinder cadence, resonant bands, motor selection and drivetrain RPM affect the sound. Wind follows speed, loose sand follows slide and wheelspin, and a short impact transient follows landing speed. Two-player mode pans the riders apart.

## Asset pipeline

The repository contains all prepared assets. Regeneration is optional. Run these commands from the repository root with Blender 5, Python 3 with NumPy and FFmpeg available. The last group downloads the CC0 recording credited in [CREDITS.md](CREDITS.md).

```sh
python3 tools/terrain.py
blender --background --factory-startup -P tools/rider.py
blender --background --factory-startup -P tools/equipment.py
blender --background --factory-startup -P tools/motorsport.py

mkdir -p build
touch build/.gdignore
curl -fL https://cdn.freesound.org/previews/450/450020_612689-hq.mp3 -o build/onboard.mp3
ffmpeg -y -i build/onboard.mp3 -ar 44100 -ac 1 -f f32le build/onboard.dat
python3 tools/sound.py
tools/check
tools/godot --audio-driver Dummy -s tests/art.gd
```

The converted vehicle GLBs have named wheels and steering assemblies. Preserve these nodes and axle origins if changing geometry. Before swapping in a new vehicle, update the geometry constants in `machine.gd` and the peg, seat and grip anchors in `rig.gd`. The generated rider uses per-part vertex occlusion and independent rigid meshes for the articulated limbs.
