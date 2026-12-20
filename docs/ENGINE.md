# Simulation and rendering

## A tick on the sand

1. Godot calls `src/main.gd` at 120 Hz. A local input slot belongs to one controller ID or one keyboard layout. `src/controls.gd` normalizes the axes. Rider one and rider two may use any combination of the available devices.
2. `src/machine.gd` simulates a rigid chassis and a rotating, independently sprung contact for every wheel. The +Z axis faces forward, +X points left, +Y points up. Positions use metres, time uses seconds and mass includes the rider. Each chassis has a diagonal body-space inertia tensor. Wheel speed is in radians per second.
3. Each wheel samples the shared base plus sand displacement. Forces include speed-dependent engine thrust, wheel torque, braking, rolling resistance, drag, suspension, and a combined longitudinal and lateral grip limit. Ruts alter traction, drag and the contact normal. A progressive damper and inelastic impulse at the travel limit absorb impacts.
4. The semi-implicit Newton–Euler step integrates linear and angular momentum. Rider assist balances the bike at low speeds and banks it through turns. Off the ground, steering, roll and pitch inputs change torque. Releasing the controls helps the rider level for landing. Collisions use capsule contacts, including angular impulses for glancing hits. These are tuned dynamics with assists. There is no manufacturer telemetry, detailed clutch or flexible tyre carcass model.
5. Loaded moving wheels sweep a tread across the shared sand, cutting a depression and pushing up two shoulders. Knob spacing follows wheel rotation. Sideways slip smooths those knobs. Airborne wheels do not write to the sand. Both players can feel, see and deepen the existing ruts.

## The landscape

The terrain generator builds 3,072 × 3,072 elevation samples with 2 m spacing and 1/320 m vertical quantization. The resulting 6.144 km square covers 37.75 km² before the base repeats. The intro kickers blend into the surrounding ridges. `src/sand.gd` and `shaders/sand.gdshader` use the same height coordinates.

Each modified 10 × 10 m patch adds 128 × 128 displacement samples, about 7.8 cm apart, encoded in millimetre-scale increments. The session cache retains up to 4,096 patches, about 64 MiB of raw samples. The oldest allocated patches expire first. The system models the surface as a deformable heightfield. It cannot excavate caves or conserve the mass of every grain. Dust and spray are visual effects.

Each camera has a terrain mesh with ten concentric resolution levels and a local displacement texture. Fine tracks fade near the edge of the camera’s patch grid and return when revisited. The terrain is visible only to its assigned camera. Both cameras render the same riders and spray. `src/rig.gd` aligns the hubs with the simulated suspension and solves arms and legs to fixed grip and peg targets. `src/chase.gd` checks its camera boom against the surface.

## Sound

`src/sound.gd` crossfades three engine recordings cut from one source, changes pitch with drivetrain RPM, and reduces engine load during shifts and jumps. The quad uses a lower tuning. Wind follows speed, loose sand follows side slip, and a short impact transient follows landing speed. Two-player mode pans the riders apart.

## Asset pipeline

The repository contains all prepared assets. Regeneration is optional. Run these commands from the repository root with Blender 5, Python 3 with NumPy and FFmpeg available. The last group downloads the CC0 recording credited in [CREDITS.md](CREDITS.md).

```sh
python3 tools/terrain.py
blender --background --factory-startup -P tools/rider.py

mkdir -p build
touch build/.gdignore
curl -fL https://cdn.freesound.org/previews/450/450020_612689-hq.mp3 -o build/onboard.mp3
ffmpeg -y -i build/onboard.mp3 -ar 44100 -ac 1 -f f32le build/onboard.dat
python3 tools/sound.py
tools/check
tools/godot --audio-driver Dummy -s tests/art.gd
```

The converted vehicle GLBs have named wheels and steering assemblies. Preserve these nodes and axle origins if changing geometry. Before swapping in a new vehicle, update the geometry constants in `machine.gd` and the peg, seat and grip anchors in `rig.gd`. The generated rider uses per-part vertex occlusion and independent rigid meshes for the articulated limbs.
