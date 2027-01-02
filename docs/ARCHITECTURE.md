# Where to work on Slipcrest

Start with `project.godot` in Godot 4.7 .NET and `Slipcrest.sln` in a C# editor. Use .NET SDK 10 and Python 3. Run `tools/check` on a fresh checkout. [Testing](TESTING.md) covers shorter iterations.

## Follow a ride

Paths are relative to `src/`. A filename without a directory shares the preceding directory in its row.

| Change | Start here | Responsibility |
|---|---|---|
| Startup | `main.tscn`, `RideGame.cs`, `game/LoadingSteps.cs` | Restore the profile, prepare shared assets and build the garage. |
| Launch and travel | `game/RideGame.Session.cs`, `RideGame.Prepare.cs`, `RideGame.Players.cs` | Set up riders, switch worlds and warm the active views. |
| Input | `input/DriverInput.cs`, `KeyBindings.cs`, `game/RideGame.Controls.cs` | Read physical controls, apply bindings and route menu commands. |
| Physics | `game/RideGame.Physics.cs`, `simulation/vehicles/VehicleDynamics.Tick.cs`, `VehicleDynamics.Ride.cs`, `VehicleDynamics.Roll.cs`, `VehicleDynamics.Hits.cs` | Step each machine, resolve interactions and settle the shared surface. |
| Ground | `simulation/terrain/Island.cs`, `Mixture.cs`, `TerrainField.cs`, `SandSimulation*.cs`, `SoilGrid.cs` | Read the survey, mix the materials, add fine relief, move sand and publish changed cells. |
| Water | `simulation/terrain/Water.cs`, `Sea.cs`, `Swell.cs`, `simulation/vehicles/VehicleDynamics.Stir.cs`, `rendering/terrain/WakeHistory.cs`, `WakeField.cs`, `Breakers.cs` | Compute levels, flow and wetness, draw the lips of curling waves, and draw wakes and spray from the forces on each tire for live views and replay. |
| Places and tracks | `gameplay/Places.cs`, `Trail.cs`, `TrailRun.cs`, `ui/RideAtlas*.cs` | Share start IDs and route geometry across travel, maps and timing. |
| World | `world/DesertMap.cs`, `WorldContacts.cs` | Stream sites and reuse their placements for scenery and collisions. |
| Landmarks | `world/Landmarks.cs`, `LandmarkModel.cs`, `LandmarkSolids.cs`, `Strewn.cs`, `Rubble.cs`, `Timber.cs`, `Groundwork.cs`, `rendering/terrain/Holes.cs`, `simulation/terrain/Passage.cs` | Stand models on the ground, spread loose pieces, move those that somebody pushes and answer for solids, tunnels and decks. `Groundwork` holds what the ride itself needs, without meshes, and `Holes` opens the drawn ground. |
| Vegetation | `world/VegetationWorld.cs`, `CoastalForest.cs`, `Deadfall*.cs`, `rendering/terrain/ForestView.cs` | Share plant placement and physical trunks while each camera selects detail, and show trees that broke. |
| Events | `gameplay/RaceSession.cs`, `RaceRun.cs`, `ChallengeSession*.cs` | Score local rides and validate challenge progress. |
| Multiplayer | `network/FriendRide.cs`, `RoomRide*.cs`, `simulation/multiplayer/` | Separate transport and session membership from prediction and contact replay. |
| Presentation | `game/RideGame.Presentation.cs`, `rendering/`, `camera/`, `audio/` | Update rigs, cameras, terrain, effects, stereo mixing and replay. |
| Storage | `storage/TrailStore.cs`, `TrailArchive.cs`, `RidePreferences.cs` | Manage track slots, checked archive blocks and device settings. |
| Export probe | `RideProbe.cs` | Exercise the packaged game with `--headless -- --verify`. |

## Ownership and order

A local ride owns one sand simulation and one machine per rider. Both cameras see the same edits. Rescue practice and network sessions use separate sand instances. The immutable survey bytes and textures can outlive a session. Each ride owns its clock, edits and active grains.

At 120 Hz, `StepRide` consumes the local controls or predicted input. Wheel order matters because a later contact can encounter an earlier cut. Keep deterministic work on simulation time, in metres, seconds and radians. Keep camera position, draw order and wall-clock timing out of that work.

Use typed arrays for repeated operations. `GrainWorld` stores movement and load in parallel arrays and compacts settled parcels in order. `RiderWorld` maps peer IDs to pose and motion slots. `GroundCache` can discard clean samples without losing edits. `SoilGrid` batches dirty channels and `TrackAtlas` shares texture layers between views until the visible windows need independent pools.

## Boundaries

C# owns the scenes, state transitions and solver. GDScript draws the loading cover and interface in `ui/`. Keep the script-facing methods used by those views and by the test harnesses. A packed array returned to GDScript is a copy. Only Debug builds compile the C# fixtures under `tests/`.

Stable place IDs survive changes to menu order. Preserve legacy slot fields in room and save formats. Check packet sizes and ranges before applying inputs or terrain repairs. Update both the CPU and shader readers when a survey layout changes.

See [Engine](ENGINE.md) for data formats, rendering and asset generation.
