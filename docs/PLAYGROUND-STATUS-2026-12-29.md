# Slipcrest playground progress · December 29, 2026

The stable updater serves [0.33.2](https://github.com/GriffinBoris/slipcrest/releases/tag/v0.33.2) at `471ef6f`. The local `codex/offroad-playground` branch adds build and test improvements (`62df3bf`), trail deformation (`70b702d`), online starts and travel (`1e8dd9a`), consistent ride menus (`f00f6a0`), and the Whaleback dunes, sky and allocation work that had been kept as separate prototypes. The original `checkpoint/pre-playground-0.32.0` remains at `f8203b0`.

## What players have in 0.33.2

- **Map and terrain.** Kestrel Coast runs along the north side of the desert. Whaleback Dunes connects the inland sand to the beach. Alder Flats adds a wooded creek, deformable mud, pines, reeds and physical trunks. Sundial Canyon has 13 graded trails totaling 13.615 km, plus an arch, jumps and alternate lines.
- **Water and vehicle physics.** Wet tread loses grip under lockup. Partly submerged wheels experience drag and buoyancy. Front wheels affect the water the rear wheels encounter. Tires displace sediment, leave ruts and raise wakes. Deep-water recovery releases the tow. All six vehicles completed both directions of every canyon trail in controlled drives.
- **Graphics and audio.** Coastal cliffs, overhangs and sea stacks shelter the surf. Headland reflections, breaking waves, wet spray, wheel wakes and vegetation add detail. Both cameras share sky lighting. Water audio responds to wheel contact, depth and slip. Private recordings were preserved.
- **Gameplay.** Heron Wash and the ford/bank race at Heron Fork work solo and in split screen. Sundial has directional times by vehicle, crew progress and a workshop unlock. Existing races, tag, towing, tricks and the six-vehicle fleet predate this pass.
- **Multiplayer.** The coast works in ten-seat online rooms. In 0.33.2, choosing a coastal start through solo setup puts the group at Razorback. Ride north. A distant room start can hide the beach beyond the old riding boundary. See the [version-specific directions](FRIENDS.md). Heron remains local on the public service.

## Finished locally since 0.33.2

| Report from play | Change on the branch |
| --- | --- |
| Finding water online required a trip through solo setup | Choose **Drop zone** directly above **Create ride** in Online free ride. Preview the terrain and start the group together. Use **Pause → Map → Places** to travel to named starts in an existing free ride. Private pairs and LAN still use Razorback for a coastal start. |
| The edge warning appeared during free play | New offline profiles default to Open. Existing Compact preferences remain editable in **Pause → Map size**. Online free ride uses one shared square extending 30.72 km from the origin along each axis. A safety boundary remains for network coordinates. |
| Menus and instruments changed between maps | Solo, split and online use a visible drop selector. The desert and Copper Run share pause navigation, map controls and instruments. Map sits below Resume. The HUD follows the current region. Course maps show gates without moving the rider. Copper Run keeps its district roads, activities and separate progress. |
| Trail cuts stopped deepening | Graded trails now have variable loose material over the underlying ground. Rock and salt remain shallow. Repeated passes move soil into banks and affect the next vehicle. |
| Distant dunes looked flat under grey haze | Whaleback has steep oblique ridges with sharp crests and a rideable line through the forest to the beach. Clear air is thinner and bluer. Whitecaps and breaking bars appear offshore. |
| Occasional long frames in split screen | Halved allocations per frame. The worst coastal split-screen frames fell from about 40 to 22 ms. See the [measurements](PLAYGROUND.md). |
| Builds and tests took too long or stalled | Added parallel suites, shared-port locking, reusable texture imports, managed scene cleanup and quicker crash reporting. Hosted results are still pending. |

## Measurements and limits

- **Traffic.** With seed 412 on trail 6, a truck entering at 8 m/s cut 6.0 cm on its first pass and 16.5 cm after twelve. In a separate set of 156 twelve-second stationary wheelspin trials, the median deepest cut increased from 12.1 cm to 51.4 cm. Median bank height increased from 4.6 cm to 15.2 cm. These are simulated ground heights. The HUD displays filtered depth in inches.
- **Rendering.** On one M4 with Metal at 1920 × 1080, High at 85% scale averaged 64.1 FPS on the beach, 63.9 at the creek, 72.1 at Whaleback and 48.2 in coastal split screen. Performance at 70% scale averaged 66.4 FPS in split screen. Its 99th percentile frame time was 20.0 ms against a 16.67 ms target. These coastal benchmarks predate the local menu, trail and dune changes. The [playground notes](PLAYGROUND.md) hold the newer comparison.
- **Validation.** The final local run passed 71 headless suites with 8,390 checks and five separate updater tests in 55.6 seconds including the build and import. The earlier 69-suite warm workload took 116.7 seconds serially and 50.5 seconds with three workers. Texture reuse reduced local import time from 119.1 to 4.9 seconds excluding transfer. Ten-client room, camp, automatic rejoin and shared rut tests used a local relay. A separate compatible test relay passed 26 Heron race checks. The on-screen tests covered controller navigation, map zoom, pinning and the trip from the online beach start to Alder Flats. Internet latency and physical device coverage remain open.
- **Release.** The [0.33.2 workflow](https://github.com/GriffinBoris/slipcrest/actions/runs/52608044796) produced packages and passed platform smoke tests. Its gameplay job was cancelled after a shutdown failure and a stall. The tagged code passed all 69 suites and five updater tests locally. The release used the verified build artifacts. The previous stable updater downloaded, checked and extracted the 0.33.2 SteamOS package in a temporary directory.

## Remaining work in priority order

1. **World and rendering.** Improve draw distance, terrain transitions, weather and close-up asset quality. Expand the connected terrain with more varied natural lines, mountain routes, lagoon and mud areas.
2. **Frame time and architecture.** Reduce split-screen terrain shading cost and forest entry spikes. Trace the remaining 20 ms garbage collection. The Arch comparison gave little benefit at room scale. Keep Godot and C# while measuring any future SIMD, threading, compute, Jolt or BEPU experiments against equivalent workloads.
3. **Physics and materials.** Validate suspension, traction, high-speed steering, drivetrain, drift recovery, airborne controls, impacts and towing across the fleet. Expand granular flow, slope failure, erosion, sediment transport and moisture changes. Moving surf and wakes do not yet model full fluid transport. Mud pickup, drying and wash-off remain open.
4. **Online and delivery.** Verify hosted tests and packaging with the new cache. Check real network delay, prediction and reconciliation, bandwidth, reconnection and shared terrain across devices. Heron hosting needs compatible public relay support. Test Windows, SteamOS, controllers and Steam Input in real play. The local changes still need a release.
5. **Vehicles, gameplay and sound.** Improve riders, working mechanical detail, vehicle variety, tuning, progression, freestyle areas, exploration rewards and cooperative recovery. Review engine, exhaust, drivetrain, wheel slip, terrain and spatial audio at matched loudness.

See the [playground notes](PLAYGROUND.md) for the reference review, handling data and benchmark history, and [testing instructions](TESTING.md) for reproduction.
