# Simulation and rendering

## A tick on the sand

1. Godot calls `src/main.gd` at 120 Hz. A local input slot belongs to one controller ID or one keyboard layout. `src/controls.gd` normalizes the axes. Rider one and rider two may use any combination of the available devices.
2. `src/machine.gd` simulates a rigid chassis and a rotating, independently sprung contact for every wheel. The +Z axis faces forward, +X points left, +Y points up. Positions use metres, time uses seconds and mass includes the rider. Each chassis has a diagonal body-space inertia tensor. Wheel speed is in radians per second.
3. Each wheel samples the shared base plus sand displacement. Forces include speed-dependent engine thrust, wheel torque, braking, rolling resistance, drag, suspension, and a combined longitudinal and lateral grip limit. Ruts alter traction, drag and the contact normal. A progressive damper and inelastic impulse at the travel limit absorb impacts.
4. The semi-implicit Newton–Euler step integrates linear and angular momentum. Rider assist balances the bike at low speeds and banks it through turns. Off the ground, steering, roll and pitch inputs change torque. Releasing the controls helps the rider level for landing. Collisions use capsule contacts, including angular impulses for glancing hits. These are tuned dynamics with assists. There is no manufacturer telemetry, detailed clutch or flexible tyre carcass model.
5. **Assisted** applies a bounded lateral acceleration relative to the horizontal launch direction, plus forward throttle and braking. This lets you correct the landing line mid-jump without adding lift. **Ballistic** skips those forces. Pitch, roll, yaw and angular damping work in both modes.
6. A slow vehicle with throttle and front brake held can spin its driven wheels in place. The rider shifts forward on release. For 1.85 seconds the contact solver helps the tyres climb out of the lip. Recovery remains available for deep holes.

## The landscape

`tools/terrain.py` bends asymmetric windward slopes and steeper slip faces around broad basins. Secondary ridges cross the dominant wind direction, smaller crests fill the valleys, and arcs of crescent dunes break up the open sheets. The generator blends four hand-tuned launch ramps into the starter valley and limits excessive slopes across the periodic boundaries. The [National Park Service overview of dune types](https://home.nps.gov/grsa/learn/nature/dune-types.htm) illustrates the shapes that informed the design. Slipcrest uses a synthetic landscape.

The base has 4,096 × 4,096 samples at 4 m intervals, quantized to 1/128 m vertically. It spans 16.384 km on each axis, with about 372 m between its highest and lowest points. `src/sand.gd` and `shaders/sand.gdshader` sample the same heights. `horizon.bin` stores occlusion along the fixed afternoon sun direction, so distant ridges can shadow entire valleys. Regenerate it together with `erg.bin` if the elevation or lighting direction changes.

## Loose sand

Each loaded wheel sweeps a contact patch across a shared grid. Pressure, wheel rotation, slip and the depth of an existing cut affect excavation. Sliding pushes more sand toward one shoulder. Under power a fraction travels behind the tyre and lands after 0.26 seconds. Steep banks transfer height to their lower neighbours until the local slope approaches 0.655, about 33 degrees. The solver tracks disturbed cells and increases its per-tick budget when many are moving. Changes on busy slopes can take several ticks to settle.

Each 10 × 10 m patch stores 128 × 128 signed 32-bit heights in metres, about 7.8 cm apart. Repeated passes can deepen a rut. Loose banks slump back into the hole and deeper cuts resist further digging. Both riders sample that surface for suspension, grip and drag. The session keeps up to 2,048 modified patches, or 128 MiB of raw heights. The oldest allocated patches expire first. Paired transfers preserve displaced volume while patches remain resident, subject to floating-point error. The model represents one surface height per location. It does not simulate individual grains, moisture, overhangs or underground layers. Visible dust and spray illustrate the transfer.

## Rendering and motion

Each viewport draws eleven concentric levels of terrain detail. A local 80 × 80 m displacement texture is refreshed from the shared data. Fine tracks fade near its edge and reappear when revisited. The shader combines sunlight, scanned grain, directional ripples, and normals calculated from actual rut depths. Tyres flatten the wind pattern and expose darker sand. Cascaded shadows cover the first 420 m in High and 170 m in Performance. Both cameras see the riders and their spray.

`src/rig.gd` attaches the guards, wheel hardware and other accessories to the corresponding assemblies. It aligns the hubs with suspension travel and solves the arms and legs to grip and peg targets. The rider leans with the machine. `src/chase.gd` checks the boom against terrain, swings out to show stationary wheelspin and eases back on release. Pausing stops the shared simulation. Turning off Shake suppresses landing vibration and camera shake.

## Sound

`src/sound.gd` crossfades three engine recordings cut from one source, changes pitch with drivetrain RPM, and reduces engine load during shifts and jumps. The quad uses a lower tuning. Wind follows speed, loose sand follows slide and wheelspin, and a short impact transient follows landing speed. Two-player mode pans the riders apart.

## Asset pipeline

The repository contains all prepared assets. Regeneration is optional. Run these commands from the repository root with Blender 5, Python 3 with NumPy and FFmpeg available. The last group downloads the CC0 recording credited in [CREDITS.md](CREDITS.md).

```sh
python3 tools/terrain.py
blender --background --factory-startup -P tools/rider.py
blender --background --factory-startup -P tools/equipment.py

mkdir -p build
touch build/.gdignore
curl -fL https://cdn.freesound.org/previews/450/450020_612689-hq.mp3 -o build/onboard.mp3
ffmpeg -y -i build/onboard.mp3 -ar 44100 -ac 1 -f f32le build/onboard.dat
python3 tools/sound.py
tools/check
tools/godot --audio-driver Dummy -s tests/art.gd
```

The converted vehicle GLBs have named wheels and steering assemblies. Preserve these nodes and axle origins if changing geometry. Before swapping in a new vehicle, update the geometry constants in `machine.gd` and the peg, seat and grip anchors in `rig.gd`. The generated rider uses per-part vertex occlusion and independent rigid meshes for the articulated limbs.
