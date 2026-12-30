# Slipcrest playground

[December 29 progress, release status and remaining work](PLAYGROUND-STATUS-2026-12-29.md)

## Ride Kestrel Coast

Highlight **Free ride** under **Single Player** or **Multiplayer → Split screen**. Press up once to see **Drop zone**, then look at the landscape on the right. Confirm the place and press **A / Enter** once more to ride. Starting at Launch Valley, go right once for **Kestrel Beach**, twice for **Alder Flats** or three times for **Whaleback Dunes**. These three starts work in local split-screen. For a longer ride, head north from Razorback and ride over the high dunes to the water. The ocean follows the north side of the world. The warmer desert and canyon are still connected to the south.

Follow the firm strand west with the surf on your right. At the gap in the first dune, turn inland and follow the water into the marsh. At Alder Flats follow the drop heading to cross the creek under power, then try the same crossing in the ruts. The mud is deep enough to bog a spinning tire. Sustained submersion brings just that rider back to firm ground and releases a tow.

Try riding in and out of the shallow surf. The tread raises a pair of crests and the sand stirred up by the wheels hangs in the water. Watch it from above in **Pause → Replay / Photo**. You can also leave one player by the creek while the other follows the coastline.

For a fast beach run, stay on the sand past the creek. Half a kilometre west of the start the beach narrows between the pine-topped cliff and the offshore stacks. Come back east along the wet edge and ride on beyond the start to the second pass. The ledges overhang the ground and can catch the roof of a truck.

Try the open gap straight ahead of the Alder Flats start before weaving through the woods. The pale trees have forked trunks. The taller pines favor high ground. Grass, reeds and ferns bend beneath the vehicle. A tire can go through a fern, but a glancing hit on a trunk turns the chassis and a hard hit can eject the rider.

**Online free ride** has a Drop zone row above Create ride. Use **RB / E** to change it without leaving Create ride, or move up and choose with left and right. Confirm **Create ride** and share the code. You can also use **Pause → Map → Places** in an existing free ride. Select a coastal stop and press **X / C** to travel there.

The flooded east district and Heron Fork remain local.

## Ride menu

Press **Menu / Start** or **Esc**. The first two rows are **Resume** and **Map**. Press up from Resume for **Return to garage** or **Leave ride**. The ride keeps moving in a live room. Switch tabs with the shoulder buttons or **Q / E**. In a single view, press **M** to open or close the map directly if it is free in both key layouts.

Use the same map controls for the desert and Copper Run. Press **A / Enter** to pin a stop or clear the pin at Current position. Use **X / C** to travel when shown. Each district keeps its own roads and events. A solo race or tow rescue shows the start and gates. Inspect the course with **A / Enter** without moving a vehicle. The ford is blue and the bank is orange in Heron Fork.

## Ride Sundial Canyon

Start in **Free ride → Launch Valley**. Bear right from the starting line toward the numbered board and go through the sandstone arch. Follow the orange posts. At the first fork climb The Staircase for the high rim, or take the channel through Sundial Canyon. The 13 gravel trails cover 13.615 km in total. Continue straight past the last valley sprint marker for a long sandy jump through the walls. Its outer shoulders have steeper takeoffs. Use identical builds for all riders.

**Pause → Map → Trails** uses E or RB to switch tabs. Choose a trail, change the zoom with left or right and press R or Y to reverse the start. Enter or A places a waypoint. C or X takes both local riders there, facing down the trail. The place list keeps its own zoom. Online, use a pin to meet at a timed trailhead. Travel is available at named drops on the Places tab.

Ride through the first 12 metres to start timing. The last 12 metres are also clear of the clock so you can turn at a junction. Stay within 15 m of the trail. A reset, tow, swap, crash or shortcut cancels the time. Personal bests are separate for each vehicle and direction. Finish all 13 on your profile to unlock the Sundial paint and kit in the workshop. The crew count combines the trails ridden this outing on the same screen or in a room. Teammates cannot change your personal journal. The three-byte stamp travels in the existing free-ride beacon and a late joiner learns the current count from other riders.

## Ride Heron Wash

In **Single Player → Ride setup**, select **Free ride** for Activity. Change **Drop zone** to **Heron Wash** and select **Ride**. From Launch Valley, one step left reaches the wash unless a saved mark comes first. The same drop is available from split-screen setup. The flooded district is available in solo and split screen. Hosting with this drop selected starts a network ride at Launch Valley without changing the saved selection. Network rides have a dry basin, including approaches from nearby parks. Select the same build on every device.

Start on the sand and compare three lines. Go straight across the two channels in the rail, aim about 20 yards left for a steeper takeoff over the gravel bar, or stay high on the outside for a dry return. Come back down in your own wheel tracks. Try the rear brake on the damp lip, then try the same turn on dry sand. In a pair, send the heavy truck through first and follow in the quad. A rider can cut the bottom of the crossing and another rider can feel it.

**Scope.** The game uses a level water table over a deforming bed. The server forwards tire contacts. Each client derives the local water depth from the bed, which includes saved tracks. The sediment in the tire throw settles into the bed. Spray, foam and wakes are cosmetic. Partially submerged tires experience drag and buoyancy even when they clear the bed. The reservoir has no moving volume, currents or hydraulic erosion. Mud currently varies saturation, tire grip, sinkage, plowing resistance and cutting within the existing soil model. It does not yet stick to bodywork or dry over time.

### Race Heron Fork

Select **Heron Fork** at the bottom of **Single Player** or **Multiplayer → Split screen**. Take the blue waves through the ford or turn right for the orange ridges. Each rider chooses at the first gate. Hold the line through two more gates and meet at the checker. The split at the third gate compares your time with the same point in your best completed run on that route. The ghost follows the fastest complete route overall. A missed gate can be retaken from the approach side. Recovery keeps you in the race but makes the time unranked. Use the reset control after the result to run again.

In the optional development build with a compatible loopback relay and `SLIPCREST_TEST_WASH=1`, pause and select **Challenge → Heron Fork**. Other riders pause and choose **Join challenge**. The organizer selects **Start challenge**. Recovery in the room sends you back to your starting slot and the timer keeps running. Wait for a rematch to enter if you arrive after the countdown.

## Reference comparison

Checked December 29, 2026. [Steam](https://store.steampowered.com/app/2388210/Dune_Field/) lists Dune Field as upcoming for Q1 2027. The comparison uses its [developer page](https://dunefieldgame.com/) and Steam screenshots. The images support art direction observations. Handling, audio quality, latency, actual map measurements, final vehicle count and frame rates in that game remain unverified. All timings here come from Slipcrest.

| Area | Slipcrest checkpoint f8203b0 | Dune Field public material | What to test in Slipcrest |
| --- | --- | --- | --- |
| Driving | 120 Hz rigid chassis, independent wheel speed, axle slip, suspension travel, aerial torque, power slides and recovery | Force-based sand tires, visible suspension, high speed landings, wheel and pedal support | Brake release, steady-radius turn, drift recovery and landing across three surfaces in the same vehicle |
| Ground | Height changes, compaction, displaced banks, slumping, wind and saved ruts shared between riders | Persistent tracks, thrown sand settling back onto slopes, drifting dust and wet shoreline | Mass balance, repeat crossings and the time a cut takes to settle in each material |
| World and play | 13 drops plus a saved mark, an 8.192 km square riding boundary per start, parks, delivery, races, tag, course building and towing | Advertised 33,000 km² island with coast, mountain crossings, dune regions, long rallies, medals, ghosts and split times | Dense connected routes with decisions every few hundred yards. Time a dry bypass against a short submerged line |
| Vehicles and assets | Six base choices including a bike, two quads, rail, UTV and truck. Workshop builds, pressure and suspension | Three named vehicles on the site, buggy, trophy truck and Dune Spider. Cutaway silhouette and exposed mechanical parts are easy to read | Improve one rail corner with real linkage travel, tire squirm, CV boots, dust seals and LODs. Compare from chase and replay views before building another vehicle |
| Style and graphics | Warm desert palette, wind relief, procedural vegetation and real 3D tracks. At speed the midground can flatten | Strong tire shadows, distinct paint and bare-metal surfaces, layered dust and shallow water with foam in store images | Preserve contrast at distance. Lock cameras and compare low sun, noon and low settings at native output resolution |
| Sound | Per-vehicle engine recordings with load, intake, exhaust and surface layers | Developer describes engine, gearbox, turbo and tire response driven by simulation | Record matched passes at idle, lift, slip and re-entry. Compare at equal loudness, check repetition, mute, spatial cues and underruns |
| Multiplayer | Split screen and ten-player rooms, tow straps, collisions, persistent camps, predicted poses and terrain correction | Ten online drivers, AI backfill, browser and code entry, course editor | Late join into a churned crossing, dropped packets, spectator cameras, departure during a tow and two different frame rates |
| Performance | Godot 4.7 .NET with a custom C# solver. Split screen doubles view work | Advertised VR, wheel support and optional RTX upscaling. No matched hardware measurements | Measure CPU ticks separately from rendering, compare two views against one and check SteamOS and Windows when available |

## Change boundaries

- The local tag `checkpoint/pre-playground-0.32.0` preserves the clean C# runtime at `f8203b0c5dfe57d7f2d41d8c5fa7ba8029a260de`. The development branch is `codex/offroad-playground`. Inspect the original independently with `git worktree add --detach ../slipcrest-reference checkpoint/pre-playground-0.32.0`. The tag covers source and tracked assets. It does not capture saves or installed builds.
- `python3 tools/parks.py --park-only` bakes the metre grid and corresponding horizons. CPU and GPU use the same height data. `Wash.Sample` handles saturation and immersion. The drag model uses speed squared, projected wetted area and a wheel-load ceiling. Putting drag at the wetted section's center helps prevent the rear axle lifting when the front hits water. Keep ordered front and rear contacts since one reads the other's work.
- `WashSurface` draws a displaced grid over the bed. It shares a four-second trail of waves, foam and sediment driven by tire contacts, including in replay. `VegetationWorld` fills bands of the bank using existing plant batches. Wheel spray reuses the replay particle budget. The splash bed is generated once, routed with the rider and muted outside the crossing.
- The additional drop is index 14. The local GriffLab branch `codex/heron-wash` accepts that index, still rejects the reserved marked line and out-of-range drops, and keeps the same message size. The public relay accepts drops through 13. In 0.33.2 network sessions use a separate dry terrain field. A debug build with `SLIPCREST_TEST_WASH=1` can host drop 14 on a compatible loopback relay for integration tests. Release builds reject the extra network drop and flooded challenge invitations. The public relay is unchanged.

## How to choose a runtime

Keep Godot and C# for the next passes. The checkpoint contains arrays, bounded caches and ordered contact loops. It has no Arch package reference. [Arch](https://github.com/genaray/Arch) was only ever used by an optional benchmark, `tools/SurfaceBench`, which was removed after 0.34.0. The test links the real water sample and drag function. Both layouts use identical inputs, verify every result by ID and measure nine interleaved rounds after warm-up. It excludes Godot calls, dynamic entity creation and the rest of vehicle integration.

| Contacts per tick | Packed arrays | Arch 2.1.0 |
| --- | ---: | ---: |
| 4 | 8.0 ns | 14.3 ns |
| 40 | 72.9 ns | 70.5 ns |
| 4,000 | 7,416 ns | 7,165 ns |

.NET 10.0.9 on Arm64, zero measured thread allocations for both. At room size the observed difference is a few nanoseconds. That cannot explain millisecond frame costs. Test Arch again for large independent populations if a profile identifies query or lifecycle overhead. Batch contact inputs only where order is immaterial. Collect changed indices in a contiguous buffer for each renderer upload.

[Godot Jolt](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html) and [BEPUphysics 2](https://github.com/bepu/bepuphysics2) are candidates for a rigid-body workload such as loose rocks, trailer constraints and a pileup. Changing the project physics setting would leave the custom tire solver untouched. Compare the same recorded inputs, center-of-mass motion, constraint error, contact ordering, CPU p95, allocations, save restore and network reconciliation before adopting either. Keep experiments isolated from the production assembly until a win survives an end-to-end test.

## Reproduce locally

From a clean game checkout with Godot 4.7 .NET, .NET 10 and Python 3, run the commands below sequentially. Use the real graphics driver for the two rendered tests. No Steam login, network service or paid tool is needed for offline rides.

```bash
SLIPCREST_TEST_JOBS=4 tools/check
tools/godot --headless -s tests/sundial.gd -- --stress
tools/godot --headless -s tests/sundial.gd -- --stress --reverse
tools/godot --audio-driver Dummy --disable-render-loop -s tests/bed_match.gd
tools/godot --headless -s tests/wash.gd -- --stress
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 \
  --disable-render-loop -s tests/wash_view.gd
tools/benchmark --long-room --soak-seconds 36 --max-tick-ms 8.333 \
  --output build/qa/playground/candidate.json
# removed after 0.34.0: dotnet run -c Release --project tools/SurfaceBench
```

Create the checkpoint’s screenshot directory with `mkdir -p build`. Run the benchmark on the checkpoint under identical conditions, save its report outside that checkout and pass `--compare /path/to/reference.json` in the candidate run. Use three alternating runs when a difference is near the noise floor. Store timings in milliseconds, 1% lows, draw counts and spikes. Separate compile and first draw stalls from warm runs. The optional Arch project restores a NuGet package. The game has no new runtime library dependency.

For ten-player and camp tests, point `GAME_RELAY` to the local GriffLab checkout on `codex/heron-wash` and `RELAY_PYTHON` to Python with that checkout's relay requirements. Run `SLIPCREST_TEST_WASH=1 tools/check-copper-rooms room_ride room_camp`. This starts loopback servers only. Run again without the flag to cover the existing starts. Leave the live service alone during development.

## Next passes

Focus first on the connected map, graphics, handling and performance. Compare the beach, mud crossing, dune approach and two separate cameras before and after adding woodland, rocks or water effects. Leave smaller activities and additions to the fleet for later. Start with a trace or a failing driving case. Keep previous measurements and add a short dated result with hardware, change, test and next question. Only keep an optimization that improves the measured bottleneck without breaking the driving or visual checks.

1. **Split-screen rendering.** Daylight reached the initial p95 goal. Target a sustained 16.67 ms per frame at unchanged scale. Profile terrain rings, moving weather and duplicate vegetation uploads. Inspect wheel contact, ruts, grass and the horizon.
2. **Wet driving.** Keep checking the new wheel immersion model against the coast, slalom and braking traces. Extend the delayed two-rider dig to tandem runs through one groove at different frame rates.
3. **Cooperative recovery.** The timed fork, personal ghost and spectator entry are playable. Test a stranded truck in the wet channel with a dry return. Compare extraction from both banks and preserve the shared bed.
4. **Material and model pass.** Add a tire pickup and wash-off layer tied to distance traveled. Give the rail a working exposed axle and suspension detail. Check close, medium and distant silhouettes under the same lighting and draw budget.
5. **Sound and fleet.** Tune engine load, drivetrain whine, splash entry and exit by ear at matched perceived volume. Prototype one lightweight rear-drive buggy only if its acceleration, turn-in, recovery and jump behavior add a distinct choice.
6. **Device and networking pass.** Validate Linux Vulkan and Windows alongside Metal, with controller and keyboard. Exercise packet delay, seat changes, departures and save migration. Test physical Steam hardware only when requested. Keep updates local until explicitly authorized.

## December 29, 2026 · Heron Wash

Apple M4, Metal Forward+, Godot 4.7 .NET, High, output 1920 × 1080, 85% 3D scale. Uncapped editor builds with dummy audio. Run order was checkpoint, wash, wash, checkpoint in a clean worktree. The old checkout needed its screenshot folder created before the wind probe. The two changes of direction give a rough estimate of variation. More samples are needed before claiming a speedup.

| Scenario | Checkpoint 1 | Wash 1 | Wash 2 | Checkpoint 2 |
| --- | ---: | ---: | ---: | ---: |
| Garage FPS | 62.2 | 60.5 | 60.3 | 58.8 |
| Solo FPS | 58.9 | 56.9 | 57.4 | 56.1 |
| Split FPS | 37.9 | 36.8 | 37.3 | 35.3 |
| Split 1% low FPS | 24.7 | 22.8 | 31.5 | 17.8 |
| Drift FPS | 65.5 | 63.5 | 63.4 | 62.9 |
| Drift 1% low FPS | 40.6 | 38.4 | 33.5 | 37.7 |
| 36 s drift FPS | 65.2 | 63.3 | 62.1 | 62.2 |
| Full lock CPU p95 ms | 1.355 | 1.645 | 1.619 | 1.524 |
| Basin CPU p95 ms | 0.570 | 0.575 | 0.607 | 0.587 |
| Short room CPU p95 ms | 1.480 | 1.923 | 1.568 | 1.689 |
| Sustained room CPU p95 ms | 1.691 | 1.699 | 1.821 | 1.653 |

The standard performance routes are the same dry routes on all four runs. The first candidate missed the short-room relative p95 limit. The repeat passed the comparison. Both stayed under 8.33 ms at p95, but short spikes above a tick still occur. Investigate full-lock work and the split-view draw peak of 2,308 compared to 691 solo. The new route has no equivalent in the original build. Its 519-frame rail run measured 15.91 ms median and 19.62 ms p95 for advance, presentation and forced draw submission, excluding still captures and the wait for the next frame. Those measurements are not presented FPS.

- All 59 headless suites passed. The 54 scripted entries cover six vehicles, three seeds and three throttle settings. A rail entering at 33 m/s with full throttle, rear brake and steering peaked at 35° of wet slip without crashing. A separate build of both park surveys reproduced the tracked files byte for byte.
- The real renderer was inspected at the drop, each ford, the bar, the exit and split view. The filtered wind field replaced the first version's visibly repeating waves. The audio tests cover signal controls and lifetime. Speaker quality, Valve hardware and a remote internet route are untested.
- Paired replay reproduced encoded terrain exactly. With a local WebSocket relay, 13 Python tests and the 28-check ten-rider ride passed. After a native shutdown crash, sockets are now disposed explicitly and the room harness drains queued frees. Three consecutive ten-rider runs passed with clean exits. The cause of the original native crash is unconfirmed.
- The 17-check wet camp run saw a 487 mm cut on the host and 382 mm on the guest under throttle. Two seconds after moving clear those values settled to 361 and 362 mm. The restored guest received a 339 mm cut, drove through it and rejoined after interruption. Another save taken directly under load restored within 5 mm. **Next multiplayer priority** is the active cutting gap. Measure stroke age and correction latency before changing send rate. Distinguish a moving contact from a settled patch and verify continued mass conservation.

## December 29, 2026 · Two cameras and one sky

The first split-screen pass surpassed the 10% frame-time goal in daylight. On the same M4 and Metal Forward+ at 1920 × 1080, compare Heron Wash `65076e9` to the moving shadow meshes and cached daylight. The routes, number of riders, sun, foliage and render scale were held fixed **within each pair**. Each cell is one uncapped run. The 70% baseline used a detached checkout with the new benchmark controls copied in.

| Route and scale | Mean FPS before → after | 1% low FPS before → after | p95 ms before → after | Peak draws before → after |
| --- | ---: | ---: | ---: | ---: |
| Solo, 85% | 55.2 → 66.1 | 43.3 → 52.5 | 20.26 → 17.15 | 691 → 359 |
| Split, 85% | 35.7 → 45.3 | 22.9 → 27.7 | 30.97 → 23.84 | 2,307 → 1,173 |
| 36 s drift, 85% | 61.1 → 72.3 | 43.3 → 50.6 | 19.81 → 16.96 | 567 → 334 |
| Solo, Performance | 71.5 → 90.5 | 62.1 → 75.6 | 15.27 → 12.70 | 693 → 361 |
| Split, Performance | 43.8 → 58.9 | 27.6 → 35.6 | 26.84 → 18.61 | 2,322 → 1,179 |

One split shot fell from 1,445 to 319 shadow draws. Blender combines rigid casters in the frame of the moving part and skips numerically tiny bevels. Tires that deform still cast from the visible surface. Rigid batching alone took split p95 to 29.50 ms. References to [camera position in a sky shader](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/sky_shader.html) force radiance updates even if a preset replaces the result with a panorama. Daylight, low sun and storm now use the same panorama math without that dependency. The camera-relative cloud layer remains in night, dusk and cycling weather. The rendered sky test visits all six skies and checks both views on return. The 36-second comparison passed, with sustained ten-rider simulation p95 of 1.70 ms. GPU timestamp queries were unavailable on this Metal run. Frame times include CPU work.

Next, pursue stable 60 FPS in both views, checking horizontal play, cloud motion and busy terrain. Verify locally on more hardware before extrapolating. [MX vs ATV Legends](https://mxvsatvlegends.thqnordic.com/) highlights variable hazards and trail choice, and [SnowRunner](https://www.focus-entmt.com/en/games/snowrunner) highlights cooperative recovery. Heron Fork tests a timed route choice designed around Slipcrest’s wet bed and vehicles.

The stacked 85% cycle benchmark averaged 33.1 FPS split and 54.0 solo. It changes both orientation and weather, so measure each variable independently before choosing a fix. In a separate frozen shot at the ford, stacked daylight measured 22.26 ms median and 23.31 ms p95.


## December 29, 2026 · Sediment and contact timing

Every UTV tire stroke reached the second rider in a controlled test. Applying four strokes before one settling step changed the next stroke’s starting surface. Underwater clumps also felt wind and could ricochet. A four-tick offset between clocks produced a different landing, sometimes changing the local bed by several tire widths. Pacing alone increased mean wet error from 40.0 to 67.3 mm. Adding water drag, saturation and dispersed landing made the steady-delay reconstruction agree within 0.01 mm at the same stroke age. Timing and soil transport both matter.

| Real inputs, 220 ticks | Mean live error before → after | Peak live error before → after | Mean at matched time after |
| --- | ---: | ---: | ---: |
| UTV, 8 ms one-way | 40.0 → 14.5 mm | 201 → 115 mm | <0.01 mm |
| UTV, 67 ms one-way | 59.3 → 31.6 mm | 258 → 218 mm | <0.01 mm |
| UTV, repeated 100 ms stalls | 96.3 → 40.4 mm | 926 → 187 mm | 32.3 mm |
| Rail, 8 ms | 61.3 → 13.7 mm | 286 → 78 mm | <0.01 mm |
| UTV on dry sand, 8 ms | 12.1 → 9.2 mm | 57 → 20 mm | 0.28 mm |

The first two columns use the **same current contact point and wall tick** for both riders. The last column allows for the transport and batching delay. During stalls the comparison uses the nominal link delay, so the extra queue time still counts. The UTV sent 500 contacts before and 493 after the physics change. Each side applied every transmitted contact. The 30 Hz send rate and bytes per contact stayed fixed. There are still large instantaneous discrepancies under load. In a sweep over five stall phases for each of two vehicles, staggered catch-up averaged 34.0 mm live error. Immediate two-step recovery after four ticks averaged 40.9 mm.

The local WebSocket camp test measured 17.6 mm mean and 129.9 mm peak error over the dig. At release the host and guest read 299 and 308 mm. Both reached 79 mm after two seconds. A returning guest received a 77 mm rut and made physical contact. Compared with the first Heron Wash pass, more material now falls back near the wheel. This difference warrants further testing of repeated crossings and wet grip. The 54 entries and rail slide passed, alongside 28 wet and 27 dry ten-rider checks and both camp tests. The new `tests/sediment.gd` and `tests/ford_sync.gd` are part of `tools/check`. Both riders must use the same build. Keep public infrastructure unchanged.

The 61-suite check and 36-second M4 comparison against the sky revision passed. On the existing dry scenarios the new build averaged 68.5 FPS solo, 46.6 split and 74.9 during the soak. There was one split frame spike. The sustained room CPU p95 stayed at 1.70 ms. These runs check for regressions on the same routes. Measure the wash itself separately.

## December 29, 2026 · Heron Fork

The first runout dropped sharply after the finish and threw an MX rider in one of 24 approaches. A fan of gravel now carries the center of the crest down into the ravine. The new bake changes 11,839 metre samples between Z = 374 and 477 m. Both channels and the gravel bar retain their original heights. Repeating the bake produced byte-identical heights and horizons. The steering test also exposed a full-throttle ATV that ran 2.2 m wide. Leading the final turn earlier fixed the test line without changing the gate.

All 108 runs through the actual steering, tire and bed models cleared the correct gates, surface and runout. The following times are full throttle on seed 0 from a fresh bed. They measure one scripted driver. A fresh launch in the game can give a different time due to countdown settling, starting lane, prior tracks or other riders.

| Vehicle | Ford, s | Bank, s |
| --- | ---: | ---: |
| MX 450 | 10.48 | 10.14 |
| ATV 700 | 11.25 | 10.22 |
| Sand Rail 1600 | 10.58 | 10.38 |
| Dune Twin 350 | 11.00 | 10.37 |
| Turbo UTV | 10.80 | 10.73 |
| Trophy Truck | 10.87 | 11.23 |

At 30 displayed frames per second the solo, side-by-side and stacked runs all finished. The engine rendered 454, 454 and 529 frames respectively. The last pair swapped routes. This is a motion and replay test with a fixed clock. See [validation](TESTING.md#race-the-ford-against-the-bank) for reproduction and [the engine notes](ENGINE.md#heron-fork) for timing and recovery rules.

The local relay passed 26 fork checks with two entrants and a late spectator. The rematch swapped routes. One rider recovered on the grid while the other continued. Ten riders at the wash passed 28 checks, followed by 18 camp and reconnect checks. On the M4, the usual 36-second comparison against the sediment pass passed the regression limits. Solo measured 64.8 FPS and split 43.8 FPS with a 26.03 ms p95 and 1,173 peak draws. Sustained room CPU p95 was 1.69 ms. The frame test drives the reference course. Use the fork test for this event's visuals.

## December 29, 2026 · Water motion

The old wedge turned with the chassis and vanished on a hop. The new wake retains its path during the hop, sheds foam out to both sides of the tracks, then leaves ochre sediment at each patch of bottom contact. On the rail slide the probe observed 55 submerged tire samples while the whole vehicle was clear of the bed. Those samples added no sediment. Ten vehicles held in continuous immersion produced 4,800 simultaneous impulses. Sampling and packing them averaged 41.7 µs with zero measured thread allocations. This is a synthetic CPU load, separate from the loopback and graphical tests.

The first moving crest was too broad. Directing more energy across tire travel and reducing foam in the center preserved the separate tracks. The rendered check reproduced the saved surface exactly on rewind and resume in six configurations, including split, night and Light terrain. On the M4, the straight 519-frame crossing changed from 14.31 to 15.10 ms median and 18.32 to 18.98 ms p95. The 180-frame two-rider turn changed from 19.18 to 19.72 ms median and 22.20 to 24.61 ms p95 with full optics. Performance measured 15.56 ms median and 18.70 ms p95 on that turn. These are single runs on Metal, 1920 × 1080 output. Load and resolution vary by preset. The new visual detail costs some frame time. Keep measuring at speed and with a full group.

The next contact question is whether submerged tread should lose all drag when it skips off the bottom. Measure that transition separately from the normal rolling and braking response. [Engine notes](ENGINE.md#visible-water-and-wheel-wakes) and [test instructions](TESTING.md#water-motion-and-replay) describe the limits and inputs.

## December 29, 2026 · Stable playground and braking

The 0.32.1 build keeps the flooded district local. On a loopback copy of the existing relay, ten riders joined after the host selected the wash and started in Launch Valley. The session passed 31 room checks and 16 checkpoint checks. The local-only fallback also applies to LAN and private pairs. With a separate development relay, the optional flooded session passed 31 room, 18 checkpoint and 26 Heron Fork checks.

The level-bed experiment initially recorded 22 crashes in 108 neutral-rider braking runs. Saturated tread now loses grip when locked. The damper filters the slope of the wheel's own outgoing trench, and a front load spike cannot increase the drag ceiling beyond the static wheel share. Repeating all 432 coasts, stops, slaloms and brake releases produced zero crashes. All 72 dry control traces retained identical metrics. Another 324 stops on the bike and quads from 12–32 m/s had no crashes. The longest took 4.58 seconds to slow from 32 to 3 m/s. The real two-channel test passed 54 entries and the controlled rail slide reached 21.4 degrees. Both courses passed all 108 full-distance drives.

| Stock tread, 17 to 3 m/s | Dry | Saturated lip | 19 cm water | 57 cm water |
| --- | ---: | ---: | ---: | ---: |
| MX 450 | 15.0 m | 19.4 m | 16.5 m | 16.2 m |
| ATV 700 | 13.7 m | 19.9 m | 16.5 m | 16.3 m |
| Sand Rail | 12.5 m | 20.0 m | 16.6 m | 16.1 m |
| Dune Twin | 13.1 m | 19.3 m | 16.1 m | 15.9 m |
| Turbo UTV | 12.5 m | 20.3 m | 16.8 m | 16.2 m |
| Trophy Truck | 12.6 m | 21.5 m | 18.5 m | 17.1 m |

The distinction between 38 and 57 cm is small for most vehicles. The contact-only drag ceiling still hides the effect of partially submerged wheels above the bottom. Check the next model against these distances, side-slip recovery and high-speed entries.

## December 29, 2026 · Terrain visibility after the release candidate

In the fixed native solo shot the complete surface took 49.0 ms per frame. Replacing the terrain fragment shader with a flat color brought that to 16.3 ms. Removing visible rigs saved less than a millisecond in the same shot. This directed the next work toward the ground.

Each camera projects its field of view onto the horizontal plane. A vertex beyond the projection and a full triangle of margin can skip surface evaluation regardless of dune height. The independent shadow mesh stays intact. Near-vertical cameras keep the full grid. Direct lights still see scanned grains, exposed rock and wind ripples. Indirect lighting now samples the terrain and displaced rut walls so the renderer can skip microscopic grain work in its normal prepass. This changes the shading of fine detail. The camera optimization alone matched all 18 frozen reference views exactly in the first controlled comparison on both Metal and Vulkan on the M4. Adding the missing-ground control produced 17 exact Metal pairs and a maximum difference of one 8-bit level. All 18 Vulkan pairs still matched exactly.

| M4, 1920 × 1080 | Mean FPS before → after | p95 ms before → after |
| --- | ---: | ---: |
| 85% solo | 66.1 → 71.5 | 16.85 → 15.48 |
| 85% side by side | 45.5 → 50.2 | 24.37 → 21.93 |
| 85% solo, 36-second drift | 73.3 → 77.2 | 16.76 → 15.92 |
| 85% side by side, frames presented at 120 Hz | 46.8 → 49.1 | 23.26 → 22.38 |
| Performance side by side | 58.9 → 65.1 | 18.61 → 17.00 |

The Performance run still missed the 16.67 ms budget at p95 and its 1% low was 37.7 FPS. The fixed native solo shot was about 38 ms after the lighting change. Check other hardware before generalizing. A Mac Vulkan run uses a translation layer and cannot establish SteamOS performance. [Testing instructions](TESTING.md) include the display and clipping checks.

The first Vulkan solo run recorded two long frames and a 3.3 FPS 1% low. Repeating the route gave 71.2 FPS and a 59.5 FPS 1% low. One split spike persisted, with a 29.6 FPS 1% low. Keep cold and warm timings separate. The explicit four-channel contact lookup eliminated dynamic vector extraction diagnostics on the Mac Vulkan path.

## December 29, 2026 · Wheel forces after 0.32.1

A tire at full droop now starts slowing on entry while it still clears the bed. Support from displaced water unloads the tread. Lateral pressure acts when sliding or yawing. A rear wheel in line with its leader meets less water until the channel refills. Turning out of that line restores side drag. This is a local tire model over a fixed water table. Old Heron Fork records remain under their original key.

Run `tools/godot --headless -s tests/ford_dynamics.gd -- --stress`. On M4 the 756 drives plus the immersion and airborne checks passed. The first version without the cleared channel pitched the bike over on six high-speed stops. The current version completed all stops, with a peak pitch of 10.26° and worst exit yaw rate of 0.111 rad/s. At 0.19 m water depth and 17 m/s entry, a coasting stock UTV retained 9.20 m/s after two seconds versus 7.94 in 0.32.1. Braking to 3 m/s took 19.68 m versus 16.78. Dry times and distances were unchanged. These are simulation comparisons, not instrumented measurements on real tires.

All 54 wash crossings and 108 fork runs passed. The rail reached a 20.7° slide. A compatible loopback relay passed 31 ten-rider, 18 checkpoint and 26 race checks. The updated SurfaceBench now includes displaced volume and three-axis drag. At 40 contacts the packed loop took 787 ns per batch and Arch 772 ns, with zero measured allocations. This is a different workload from the original table.

## December 29, 2026 · First canyon survey

The new survey covers a 4 × 4 km tile around Launch Valley. A finite layer of loose material covers graded gravel, exposed sandstone and the salt pan. A fixed-wheel excavation removed 18.42 mm over exposed rock, 30.68 mm over salt and 120.69 mm over graded gravel before exhausting the available supply. Both the full wheel and the compressed multiplayer bank reached the same depths. These depths are gameplay material parameters. The GPU and CPU bed heights agreed within 1.71 mm over 90,112 samples.

The M4 1080p Metal run at 85% scale went from 71.5 to 66.9 mean FPS solo and 50.2 to 46.6 side by side. The new solo and split p95 values were 17.3 and 24.0 ms. Sustained ten-rider physics took 1.64 ms p95. This graphics cost remains a priority. The first long drift failed its 96 MiB managed heap growth limit. Reusing complete, zero-filled staging images for near tracks and the distant reduction cut 36-second allocations from 206 to 133 MiB. Heap growth reached 85 MiB in the repeat. A second-chance cache for batched tire edits then cut page loads from 385 to 325 on a separate 42-second headless run. The final pose and edit count matched at 8,314,172 edits. A separate cold-image wind reader saved only eight more loads and was left out.

The full [traversal checks](TESTING.md#traverse-sundial-canyon) covered about 162.7 km of projected progress in 156 drives. Every vehicle reached both ends of every trail without a scenery impact or a crash. The largest deviations from the centerline were 2.48 m outbound and 4.22 m on return. These tests use a look-ahead driver that brakes before tight corners. They do not establish how easily a player can spot the correct turn.

## December 29, 2026 · Sheltered shores and room checks

- Over a full wave cycle, RMS elevation was 0.266 m in open water and 0.110 m behind the western stacks at comparable depths. The three-seed driving and recovery survey passed 828 checks. Both Metal and Vulkan passed 211,968 comparisons between the rendered and simulated shelf and sea levels on this Mac.
- A ten-client test used a copy of the existing room service on loopback. Each player saw all nine others at the beach. A two-client test at the creek measured an average 10 mm difference during a burnout. Once tires left the patch, the two cuts settled to 62.7 mm. After reopening the camp a guest teleported from Razorback and received a 61.7 mm cut. These runs do not measure wide-area latency.
- On the Apple M4 at 1920 × 1080, Metal, High with render scale 0.85, the four coastal drives averaged 64.1, 63.9, 48.2 and 72.1 FPS for beach, creek, split and Whaleback respectively. Split p95 was 22.6 ms and p99 was 26.9 ms. The sustained ten-rider simulation took 1.69 ms per tick at p95. A second coastal run on Performance with scale 0.70 averaged 88.2, 89.4, 66.4 and 103.4 FPS. Split p95 and p99 were 16.15 and 20.00 ms there.
- Next, rework the high dunes inland of the coast. Measure the slopes and landings before the appearance pass. Trace slow frames on split view and the first trip through the forest. High still misses 60 FPS on the dual view.

## December 29, 2026 · Whaleback dunes and allocations

- **Dunes.** The survey of 39,668 open sand samples found 5,001 slopes above 28°, a maximum of 31.74° and 616 sharp crests. All six vehicles rode the main descent at 18 m/s without leaving the ground. Flat out they reached 42 to 50 m/s with jumps up to 73 m. All 36 drives between Razorback and the beach finished without a crash. Metal and Vulkan each matched the simulated coast at 211,968 samples.
- **Same ground, less garbage.** With and without the new caches, all six vehicles produced identical hashes of motion and terrain over four surfaces. Allocation per frame fell from 102 to 51 KiB in split screen, 159 to 71 KiB in the long drift and 98 to 46 KiB in coastal split screen.
- **Frame times.** These are averages of three runs in varied order on the Apple M4 at 1920 × 1080, Metal, High at scale 0.85. "Before" is `0bd0877`.

| Scene | Before FPS | Now FPS | Before p99 | Now p99 |
| --- | ---: | ---: | ---: | ---: |
| Split screen | 47.8 | 47.3 | 23.4 ms | 23.9 ms |
| Beach | 66.6 | 66.3 | 19.8 ms | 16.8 ms |
| Creek | 65.4 | 65.2 | 28.3 ms | 27.6 ms |
| Coastal split screen | 49.7 | 49.8 | 40.2 ms | 22.1 ms |
| Whaleback | 74.3 | 71.3 | 14.9 ms | 23.7 ms |

- **What got worse.** The dunes and sky cost 2 to 3 FPS at Whaleback. The benchmark now runs 8 garbage collections instead of 17, but one of about 20 ms lands in the Whaleback scene. The longest pause before was about 15 ms.
- Next, find what survives into that long collection. Average split-screen frame rate is limited by terrain shading, which this pass did not change.

## December 29, 2026 · Sand, paint, woodland and water

- **Sand.** Long wind ripples that fork and pinch out replace the swirling relief. Three sizes carry the texture from the front tire to the skyline.
- **Vehicles.** Panels have metal flake under a glossy clear film, with deeper colour and a sharp reflected horizon. Bare metal and carbon are smoother.
- **Woodland.** Leaves and needles are finer, conifers taper to a point, and sunlight passes through the crowns. Ground cover is denser. Tree positions and trunk collisions are unchanged.
- **Water and rock.** Wavelets are crisp, foam breaks into cells and the sun glitters near the shore. Coastal rock splits into jointed blocks.
- **Frame times.** Averages of three runs on the Apple M4 at 1920 × 1080, Metal, High at scale 0.85. "Before" is `528360c`.

| Scene | Before FPS | Now FPS |
| --- | ---: | ---: |
| Solo | 67.1 | 66.9 |
| Split screen | 47.3 | 47.8 |
| Beach | 66.3 | 66.3 |
| Creek | 65.2 | 64.6 |
| Coastal split screen | 49.8 | 49.6 |
| Whaleback | 71.3 | 71.5 |

- **Checks.** All 71 headless suites passed, and the visible bed still matches the physics bed. Captures covered all weather presets except the running clock, and the Native and Performance settings. The build has not been played by hand or measured on other graphics hardware.
- Next, replace the blurred close texture on the scanned bluffs, and soften the hard line where the forest meets open sand.

## December 29, 2026 · Plants, rock, sky and dust

- **Bugs.** Palms and acacias have drawn without trunks or branches since the C# port, because an integer division collapsed every limb. The same mistake removed the twist from tow straps. Both are fixed. The dusk and clock skies no longer show a dotted seam behind the rider.
- **Plants.** Desert trees, shrubs, yucca and bunchgrass are rebuilt. Grass and fallen leaves cover the woodland floor and flatten under tires.
- **Rock.** Arches, spires and boulders have thick beds with recessed seams. The headlands stay sharp up close.
- **Sky.** Day and afternoon use photographed cumulus. Night, dusk and the clock have drifting clouds with lit flanks. Moonlit ground is brighter and less saturated.
- **Dust.** Roost breaks into streaks, grains and tumbling clods.
- **Frame times.** Averages of three runs on the Apple M4 at 1920 × 1080, Metal, High at scale 0.85. "Before" is `e871ea8`.

| Scene | Before FPS | Now FPS |
| --- | ---: | ---: |
| Solo | 66.9 | 67.5 |
| Split screen | 47.8 | 47.2 |
| Drift | 73.9 | 74.0 |
| Beach | 66.3 | 66.3 |
| Creek | 64.6 | 63.4 |
| Coastal split screen | 49.6 | 48.7 |
| Whaleback | 71.5 | 70.8 |

- **What got worse.** The turf costs about 1 FPS at the creek and in coastal split screen. The new night sky adds 0.1 ms.
- **Checks.** All 71 headless suites passed. The visible bed, coast and track textures still match the physics. Captures covered every weather preset and the Native, High and Performance settings. Shimmer in motion has not been checked, and the build has not been played by hand or measured on other graphics hardware.
- Next, work on the wet creek banks, the animals and tents, and the aliasing along vehicle trim.

## December 29, 2026 · Woodland floor, contact, landmarks and camps

- **Forest floor.** Alder Flats has hummocks, silted hollows, roots and still water in the low spots. The tires feel all of it. Wet soil no longer stacks into spikes under a spinning wheel.
- **Where things meet.** Sand and broken stone bank against pillars, boulders and sea cliffs. Rock at the shore is stained by the tide, and the water ends in a ragged film with foam around standing rock.
- **Landmarks.** The arch, spires, boulders and trail rocks are sculpted in Blender from the shapes used for contact. The tents, radio masts and windmills are new models. The canvas is a cloth simulation, and daylight passes through it.
- **Animals.** The oryx has a continuous body, a fur material and curved horns.
- **Spray.** Tires throw dark clods from peat, crumbs that shine when wet, and sheets of water from puddles.
- **Clean-up.** White dots no longer follow the edges of vehicles and gear. The dark band on the sea horizon is gone, and shaded rock is no longer orange.
- **Frame times.** Averages on the Apple M4 at 1920 × 1080, Metal, High at scale 0.85. "Before" is `b8c2177` over two runs. A third was slow in every scene because the machine was busy, so it is left out. "Now" is three runs.

| Scene | Before FPS | Now FPS |
| --- | ---: | ---: |
| Solo | 67.5 | 64.5 |
| Split screen | 47.1 | 46.0 |
| Drift | 73.8 | 71.6 |
| Beach | 66.2 | 62.4 |
| Creek | 63.1 | 60.4 |
| Coastal split screen | 48.6 | 46.2 |
| Whaleback | 70.2 | 69.5 |

- **What got worse.** Every scene is slower, from 1% at Whaleback to 6% on the beach. The first ride into the woods still has one frame of about 44 ms. The worst there was about 25 ms before.
- **Limits.** The banks against rock are drawn only. Tents, masts and windmills still have no contact.
- **Checks.** All 71 headless suites, the woodland and coast stress runs and eight GPU comparisons passed. The build has not been played by hand or measured on other graphics hardware.
- Next, win back the beach frame rate and remove the woodland hitch.
