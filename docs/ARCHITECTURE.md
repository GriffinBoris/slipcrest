# Where to work on Slipcrest

Open `project.godot` in Godot 4.7 .NET and `Slipcrest.sln` in your C# editor. Use .NET SDK 10 and Python 3. From a fresh checkout, run `tools/check` to build the assembly, import assets and test the game. For a quick iteration after a C# edit, run `dotnet build Slipcrest.csproj` and then `tools/godot --headless -s tests/simulation.gd`.

See the [playground notes](PLAYGROUND.md) for the C# checkpoint, wet contact model, rendering, relay changes and profiling decisions.

## Start here

| Task | Entry point under `src/` | Responsibility |
| --- | --- | --- |
| Start a ride | `main.tscn` → `RideGame.cs` | Scene lifetime, initialization, saves and shutdown |
| Follow a frame | `game/RideGame.Physics.cs` and `game/RideGame.Presentation.cs` | Fixed steps, terrain settlement, view updates and rendering |
| Start or change vehicles | `game/RideGame.Session.cs` and `game/RideGame.Players.cs` | Launch, recovery, player slots and shared views |
| Shared ride interface | `ui/overlay_canvas.gd`, `ui/RideMenu.cs`, `delivery/CopperGame.Menu.cs` | One drawing scale, type system, vehicle instruments and tab layout. Both C# controllers keep the map below Resume. |
| Maps and route previews | `ui/RideAtlas.*.cs`, `ui/ReliefMap.cs` | The same relief, projection, clipped lines and player markers support desert trails, delivery stops and active gates. Course inspection never repositions a vehicle. |
| Route an action | `game/RideGame.Controls.cs`, `RideGame.Commands.cs` and `RideGame.MenuActions.cs` | Input events and command handling for the active mode |
| Read rider input | `input/DriverInput.cs` and `DriverInput.Bindings.cs` | Poll physical controls, apply response curves and validate both keyboard layouts and pad bindings |
| Tune a vehicle | `simulation/vehicles/Machine.cs` | Typed interface for menus, input and saved vehicle state. Loadouts are applied in `VehicleDynamics.Setup.cs` |
| Change the solver | `simulation/vehicles/VehicleDynamics.Tick.cs` | One fixed step, from controls through wheel forces to landing, integration and recovery. `RecoveryStrap.cs` solves towing |
| Change the surface | `simulation/terrain/TerrainField.cs` | Fixed survey, wind relief, material profiles and source images |
| Shape Sundial Canyon | `../tools/sundial.py`, `simulation/terrain/TerrainField.Sundial.cs`, `gameplay/SundialTrail.cs`, `world/Trailside.cs` | Bake relief and directional horizons, read trail stations, place signs and physical outcrops |
| Move sand | `simulation/terrain/SandSimulation.Tick.cs` | Advance the wind, moving banks, airborne grains and slope queue in a fixed order |
| Change deformation | `simulation/terrain/SandSimulation.cs` | The `.Imprint.cs` and `.Contact.cs` parts move volume across cells. `SoilGrid.cs` batches reads and writes |
| Change online prediction | `simulation/multiplayer/` | `RiderWorld.cs` advances remote poses. `InputTimeline.Prediction.cs` handles replay, corrections and display offsets |
| Synchronize terrain | `simulation/multiplayer/SweepStream.cs` | Contact encoding and replay. `RoomContacts.cs` schedules sweeps and `PatchRepair.cs` blends quiet patches |
| Encode vehicles | `network/PoseCodec.cs` and `RideCodec.cs` | Fixed packet layout, range checks, contact validation and atomic updates |
| Replay a two-rider dig | `simulation/multiplayer/SweepStream.Batches.cs` and `SandChannel.cs` | Capture the wind tile and contact order, buffer missing packets and spread catch-up over frames |
| Free ride starts | `gameplay/Places.cs`, `network/RoomRide.Drops.cs` | Share stable IDs, names, headings and landmarks across the menu, map and room. Check landing space before travel |
| Connect players | `network/RoomRide.cs` and `network/FriendRide.cs` | Room membership, session state, transport and message routing |
| Time a race or score a trick | `gameplay/RaceSession.cs` and `RaceRun.cs` | Gate crossings, race clock, record persistence, freestyle scoring and results |
| Change Heron Fork | `gameplay/HeronRun.cs` and `rendering/terrain/HeronFlags.cs` | Course geometry, route choice, splits and recovery shared by local races and room challenges. The flag shader follows the replay clock |
| Change a room challenge | `gameplay/ChallengeSession.cs` and its `.Riders.cs` and `.Beacons.cs` parts | Countdown, stale players, finish, scoring, tag transfer and packet validation for all twelve room challenges |
| Practice a tow | `gameplay/RescueTrial.cs` | Loaded tow detection, finish gate and restart |
| Change the district | `delivery/DeliveryRoute.cs`, `DeliveryRoute.Roads.cs` | Bake the road field, advance delivery and jump objectives, yield to traffic and resolve collisions |
| Change park activities | `delivery/FieldSession.cs`, `gameplay/BasinCircuit.cs` | Truck tag, launch timing, lap splits and directed gate crossings |
| Persist the district workshop | `storage/FieldGarage.cs` | Validate the seven builds and store the selected vehicle and best lap time |
| Add an event | `gameplay/` or `delivery/` | Shared events and free ride rules, or the delivery route rooted at `dune_light.tscn` |
| Add or draw scenery | `world/` and `rendering/` | Population and placement, then terrain, vehicles and effects. GPU code lives in `shaders/` at the project root |
| Wheel wakes | `rendering/terrain/WakeHistory.cs`, `WakeField.cs`, `CoastalWater.cs`, `WashSurface.cs` | Fixed tick wheel samples feed a bounded history. Local cameras, spectators and replay read world-space disturbance fields. |
| North coast | `simulation/terrain/Coast.cs`, `Surf.cs`, `rendering/terrain/CoastalWater.cs` | Shared height and sediment survey, gravity waves, camera-centered water. `VehicleDynamics.Fording.cs` handles partial chassis immersion |
| Sea cliffs | `world/BluffField.cs`, `SurfaceProbe.cs`, `rendering/terrain/CoastalBluffs.cs` | The same fitted triangles feed a static vertical collision index and the display mesh. Each eye sees the fine ground at contact distance and fixed rock silhouettes beyond it. |
| Alders, pines and bank plants | `world/CoastalForest.cs`, `BankPlants.cs`, `rendering/terrain/ForestView.cs` and `Canopy.cs` | The vehicle solver and both eyes share the same seed and trunk poses. Mesh batches and projected crowns belong to each camera |
| Draw water | `rendering/terrain/WakeHistory.cs` and `WashSurface.cs` | Capture tire disturbances, replay them in a shared texture and bend a grid around each camera. The physics water table lives in `simulation/terrain/Wash.cs` |
| Draw tracks | `rendering/terrain/TrackAtlas.cs` | Shared texture layers, per-camera visibility, seams and distance filtering |
| Change an encounter | `gameplay/Sandworm.cs` | Targeting, breach, damage and replication. `rendering/effects/WormMotion.cs` draws the same path in replays |
| Animate riders and wheels | `rendering/vehicles/RunningGear.cs`, `RiderStance.cs`, `Tumble.cs` | Suspension travel, grips and pegs, crash constraints, release and reattachment |
| Change the camera | `camera/ChaseCamera.cs` | Slope tracking, helmet and chase views, orbit, crash and tow framing |
| Change presentation | `ui/`, `camera/`, `audio/` | Menus, HUD, viewpoints, replay and sound |
| Save terrain | `storage/TrailArchive.cs`, `simulation/terrain/SandSimulation.Checkpoint.cs` | Staged writes, block checks, legacy formats and restoring the entire sand simulation |
| Change controls or saves | `input/` and `storage/` | Bindings, controller feedback, preferences, trails and updates |
| Verify an exported game | `RideProbe.cs` | The packaged executable runs the probe with `--headless --quit-after 360 -- --verify` |

## State and ownership

A ride owns one sand world and a machine for each local rider. At 120 Hz the game reads controls, steps the vehicles, resolves interactions and settles the shared ground. Distances are metres, time is seconds and angles use radians. The HUD converts display units. Rendering can run at a different rate and two cameras can view the same ride. During graphical startup the game exercises one isolated tire patch so the .NET runtime compiles the common vehicle and sand methods before the first ride. That patch never enters saves or multiplayer.

### Fixed steps and saves

`VehicleDynamics` owns a chassis and its tires. Configure it once, then call `Tick` for every live or replayed step. A tire sees material displaced earlier in the same tick. Keep this order when changing suspension or traction. `ControllerFeedback.cs` reads the resulting contacts without advancing physics.

`SandSimulation.Pages.cs` owns the height, packing and buried-floor images and their compressed archives. `SoilGrid` keeps up to 192 modified pages in a 27 MiB working set shared by the riders. Reads of untouched ground do not displace edited pages. Each batch publishes changed channels before eviction, then records the affected seams. Reading a cold page for a camera or suspension query leaves the wind schedule unchanged. Use `GetTile` immediately before a direct edit so the solver invalidates its cached copy. The trail file stores world coordinates, compressed layers, pending slopes, airborne grains and the wind schedule.

`TerrainField` shares immutable survey data across worlds. `tools/layout.py` defines the trails, river, plateaus and salt pan used by the terrain bakes. A custom test surface can override the base height, sheet or material profile. Production wheels sample C# directly. Terrain writes and scene changes stay on the simulation thread.

`Places` keeps IDs independent of menu order. Unknown and retired IDs resolve to Launch Valley. The first four bytes of new room descriptors are zero. Older saves use those bytes or the saved profile seed to find the previous track archive. New rides share one archive and one custom course.

### Components and rendering

- `DesertMap` streams typed sites at cell crossings. `Outposts` places solid fixtures and their collision shapes from the same terrain transforms.

- `RiderWorld` keeps observation, motion and pose arrays indexed by relay ID. Update them after collision and tow impulses, then run one prediction step. Remove the entity when its rider leaves.
- `GroundCache` holds the untouched bed height and soil layer for recently visited cells in fixed arrays. A collision discards a clean sample and never an edit, so the ground stays identical whatever the cache size. `SoilGrid` reuses up to 24 sets of page buffers.
- `GrainWorld` keeps movement and load in parallel arrays. It compacts settled parcels in order. Save and replay code request snapshots explicitly. `SprayFrame` projects live grains between physics updates and exposes them to tests. Replay slots hold plain `SprayBuffer` copies.
- `VegetationWorld` caches up to 512 cells per world and supplies both views. `WorldContacts` uses packed ranges of obstacle spheres for collision checks.
- `TrackAtlas` shares near and far texture pools across both cameras. Each camera owns its lookup table. A layer stays assigned to its absolute world coordinate until both views release it. If two dense windows exhaust the pool, one view allocates independent layers. The shared `SandDetail` lookup contains procedural noise inputs only.
- `WheelSpray` shares a mesh for each detail level and batches grit into one MultiMesh buffer per rider. Cosmetics read the tire impulses. Only the physical grains deposit soil.
- `ReplayHistory` stores 12 seconds of transforms in a circular buffer, with the matching spray, wildlife and sandworm poses. It reuses transform arrays and the `ReplayParticles` storage as old frames expire. A hard reset releases the node bindings. A cut drops the old timeline while retaining the rig.
- `EngineVoice` prepares the audio banks and overlapping engine segments. Godot owns stream playback and shutdown.

### Script boundaries

C# owns both scene entry points. `RideGame.cs` and the partial files in `game/` share a single scene node. `delivery/CopperGame.cs` starts district rides. The simulation uses dense arrays for frequently updated entities and has no external ECS dependency. The audio, world, camera, room, storage and update code also runs in C#.

The three runtime GDScript files draw the interface in `ui/ui.gd`, `ui/overlay_canvas.gd` and `ui/dune_overlay.gd`. Keep input decisions and state transitions in the C# owners. Existing script-facing method and property names use snake case so the HUD and test scripts can call them directly. The `tests/` directory includes GDScript harnesses and C# fixtures. Only Debug builds compile the fixtures.

For district builds, call `TuneField` once after `Setup` and `Equip`. The local driver and the remote model use this same path. Frame properties on the scene adapter are read-only. For a custom room course, add and undo gates through `ChallengeSession`. A packed array returned to GDScript is a copy.

## Verification

- `tools/check` runs gameplay, persistence, multiplayer and updater checks. Use a group such as `tools/check vehicles terrain` for a focused run.
- `tools/benchmark --cpu-only --long-room` measures heavy slides and a sustained ten-rider simulation.
- `tools/benchmark --soak-seconds 36` also measures frame times and memory on the local GPU.
- `GAME_RELAY=/path/to/game_relay/server.py tools/check-copper-rooms` starts disposable loopback rooms. Set `RELAY_PYTHON` to the relay environment's Python if needed. The menu test launches the guest itself.
- `tools/package all` on macOS exports all platforms with their own runtime. The Linux solver uses invariant globalization so SteamOS can start it without a system ICU package. The Steam installer test also checks the Gaming Mode extraction limits. Temporary outputs belong under `build/`.

See [simulation details](ENGINE.md) and [test recipes](TESTING.md) for deeper checks.
