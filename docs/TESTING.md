# Validation

Run `tools/check` on a clean checkout with Godot 4.7 .NET, .NET SDK 10 and Python 3. The runner uses one worker per pair of logical CPUs, up to three. Set `SLIPCREST_TEST_JOBS=1` for a serial run. The two LAN tests share a lock for their UDP port. It builds the C# assembly, imports all resources, runs 71 headless suites and verifies three riding layouts, all four Heron Fork gates, a tow rescue and a drag race with the same probe used inside the release executables. A clean import can take up to 20 minutes before the test runner stops it. Each suite and the ride probe in `tools/check` retain a 10-minute limit. On timeout, check the last 40 log lines in the job output. The script also fails on assertion failures, unexpected warnings and engine errors.

Both `tools/check` and `tools/benchmark` rebuild the assembly. When running a single script directly, run `dotnet build Slipcrest.csproj` first after any C# edits. The [source map](ARCHITECTURE.md) describes the simulation boundaries. The focused `tests/simulation.gd` suite checks recovery after a suspension impact, reference tire cuts, seeded terrain, tile eviction, remote corrections, input history and rider ID reuse.

For a focused run, use one or more groups. The full command without arguments still runs every group.

| Command | Coverage |
| --- | --- |
| `tools/check core` | Simulation boundaries, integration, bindings, saves, updater and executable probe |
| `tools/check vehicles terrain` | Chassis, controls, tuning, collisions and deformable sand |
| `tools/check multiplayer` | Network state, prediction and shared ground |
| `tools/check gameplay delivery` | World systems, events, route and race rules |
| `tools/check presentation` | Audio, camera, rider and model checks |

## Build and test time

Measure the import separately from the test loop. On one M4 with Godot 4.7 .NET and SDK 10.0.405, the 69 suites for 0.33.2 took 106.8 s in series and 40.6 s with three workers. The complete warm runs, including the build, probe and updater checks, took 116.7 s and 50.5 s. Keep timing benchmarks separate from both.

A fresh checkout imported in 119.1 s on the same machine. Preloading 79 texture outputs and Godot checksum files reduced that to 4.9 s, excluding network transfer. All ten terrain array outputs matched byte for byte. The [cache action](../.github/actions/texture-cache/action.yml) keys those files to the engine installer, platform, texture sources, import settings and project configuration except the release number. The editor still imports the project and builds code locally. [GitHub cache scope](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching) permits reuse from the default branch. A fresh tag may need a cold build.

After freeing the last game scene in a headless suite, call `preload("res://tests/fixtures/scene_cleanup.gd").finish(self, status)` and return. This lets local references go before the engine drains managed finalizers. Tests that inspect the scene tree after cleanup can await `drain(self)` and quit themselves. If Godot reports a fatal native crash and stalls, the runner allows three seconds for a backtrace, stops that process and reports the test as failed. The same error, warning and success checks apply on a normal exit.

## Map and menu consistency

The Open Desert and Open rooms suites exercise one-press starts, the drop selector, map position, independent tab wrapping, the single-view M shortcut, split keyboard ownership, gate inspection and location changes after travel. When checking screens, set a separate game data directory so the test has a fresh garage. Use a foreground graphics device for the following checks.

- Run `SLIPCREST_ENTRY_STILLS=1 tools/godot --audio-driver Dummy --disable-render-loop --disable-vsync --max-fps 120 -s tests/copper_entry.gd`. Compare the garage, split, workshop, solo, delivery, MX, games and online screenshots at 1600 × 900 and 1280 × 800.
- Run `tools/godot --audio-driver Dummy --disable-render-loop --disable-vsync --max-fps 120 -s tests/copper_play.gd` to check map zoom, pinning without moving, fast travel, the working mill, menu transitions and activity resets.
- With the relay paths set, run `tools/check-copper-rooms copper_menu` for two processes, controller and keyboard invites, live maps and safe return to solo. Check for the final test summary and no engine errors.

## Wear the Sundial trails

Run `tools/godot --headless -s tests/sundial.gd` after building. The suite surveys the 13 centerlines every 3 m, checks both contact solvers on stone, salt, gravel and dune sand, then measures traffic and sustained wheelspin. Run with `-- --stress` and again with `-- --stress --reverse` to drive all 13 trails in both directions with six vehicles. Test new grades with fixed inputs before changing controller gains.

For a repeatable rolling test, start on line 6 at 8 m/s with matching wheel speeds, apply 49% throttle for 94 ticks at 120 Hz and settle for 40 ticks. Preserve the ground for 12 passes. With seed 412, the truck left a 60 mm first cut and reached 165 mm after 12 passes. For sustained digs use full throttle and front brake at Sandstone Gate. The bike cut 448 mm in 8 seconds and raised a 97 mm bank. These are simulated distances in the height field. The on-screen gauge filters the contact depth over time.

## Cross Kestrel Coast

Run `tools/godot --headless -s tests/coast.gd -- --stress` for all six rigs across three seeds and throttle settings. Check the split-screen return from deep water and the fallback from an underwater start. Use `tools/godot --audio-driver Dummy --disable-vsync -s tests/coast_match.gd` on a real GPU. Repeat with `--rendering-driver vulkan` to compare CPU and shader levels at strip boundaries, the crest, the ocean and the transition inland. Rebuild the shipped survey with `python3 tools/coast.py` and the short-wave texture with `python3 tools/surf.py`. Both require NumPy.

The stress survey includes 5,760 samples at each of two soundings about a metre deep, over one 720 s cycle. Measure the RMS water level about sea level. The open beach should have twice the wave amplitude of the pocket behind the stacks, within the tolerances in `tests/coast.gd`. The shader comparison samples 23 regions, including the reflected crest and sheltered pockets. Inspect the rough sea face and the calmer inland side separately.

To exercise a coastal room, point `GAME_RELAY` at the room relay that accepts drop IDs through 13 and `RELAY_PYTHON` at its interpreter. Run `SLIPCREST_TEST_COAST=1 tools/check-copper-rooms room_ride room_camp`. This starts loopback servers only. Check the online drop selector, first two riders travelling to Wall Run and Razorback, ten beach arrivals, a shared tow, a late join after the creator leaves, a real cut at Alder Flats and a guest who joins a reopened camp. The host streams saved patches near guests. The two seats can also stream different distant sites, so compare every shared landmark and verify the radius on both views.

Run `tools/godot --headless -s tests/open_rooms.gd` for the six departure areas, pin bounds, locked travel during activities, untrusted departure messages and passenger spacing at all three coastal sites. Check both room and solo maps at least once on screen.

`tools/benchmark --coast --long-room --output build/shore.json` adds four 240-frame drives after the regular scenes. The third drive has one camera at the surf and one at the creek. These are uncapped runs with the GPU synchronized before and after each section. Use `--present` for the cost of actually swapping frames. Compare only identical option sets and hardware. The first M4 Metal development run at 1920×1080 and scale 0.85, before adding tree geometry, measured the following.

| Scene | Mean FPS | p95 ms | p99 ms | Peak draws |
|---|---:|---:|---:|---:|
| Kestrel Beach | 69.1 | 15.6 | 15.8 | 276 |
| Alder Flats | 72.5 | 15.2 | 21.1 | 309 |
| Beach and creek split | 52.9 | 20.1 | 36.7 | 603 |
| Whaleback Dunes | 76.2 | 14.1 | 14.3 | 288 |

### Woodland

Run `tools/godot --headless -s tests/whaleback.gd -- --stress` after changing the dunes, the woodland or landing forces. It surveys the slip faces, sends all six vehicles down the main descent at trail speed and flat out, then drives the 1.6 km between Razorback and the beach in both directions on three seeds. At trail speed no vehicle may leave the ground on the descent. The run takes about 100 seconds.

Run `tools/godot --headless -s tests/woodland.gd -- --stress` to check 18 ford approaches with scenery, both sides of the chassis against bark, high clearances, hard impacts, seed variation and cache eviction. Run `tools/godot --audio-driver Dummy --disable-vsync -s tests/terrain_arrays.gd` to compare both cameras across a canopy cell boundary.

For a cold terrain traversal run `tools/godot --audio-driver Dummy --disable-vsync --disable-render-loop -s tests/woodland_stream.gd -- --pace`. A fresh process traverses 2.09 km from inland across the wood line. Remove `-- --pace` to test the same loads during a fast camera relocation. The 1,045 measurements time the production terrain update alone, excluding drawing, frame pacing and physics. On the M4 the first version spent 33.8 ms creating the woodland on approach. The shared materials and streamed assets measured 0.60 ms at p95, 2.17 ms at p99 and a 6.20 ms peak in the paced test.

After adding the woodland, the same High benchmark as above reached 68.0, 65.9, 50.6 and 74.6 FPS respectively. The ten-rider sustained test measured 1.62 ms at p95. In the Performance preset at 70% scale the four shorter coastal drives averaged 95.7, 93.2, 68.3 and 108.4 FPS. The split showed 15.85 ms at p95 and 16.74 ms at p99. These figures describe developer hardware and individual runs.

The game loads the baked library, packed material scans and silhouettes directly. Rebuild them after changing the generators with the following steps. The texture tools need Pillow and the source paths in `docs/coast-sources.json`.

```sh
python3 tools/ground-sources.py --coast
python3 tools/branches.py
dotnet build Slipcrest.csproj
tools/godot --headless -s tools/coast_materials.gd
tools/godot --headless --editor --import
tools/godot --resolution 640x768 --audio-driver Dummy --disable-vsync --disable-render-loop -s tools/stand_bake.gd
tools/godot --headless --editor --import
```

### Headlands and beach clearance

`tests/strand.gd` checks the beach at three distances from the tide, compares the spatial index to full triangle queries and strikes a wall and an undercut with each chassis. The extended sweep checks every third face of the eight shelves. Both directions together drive 22.56 km under power using a 120 Hz simulation with a 30 Hz steering loop. The reference runs used seeds 412 and 19. All six vehicles reached the end in each direction, with a maximum offset of 0.45 m from the intended line.

```sh
tools/godot --headless -s tests/strand.gd -- --stress
tools/godot --headless -s tests/strand.gd -- --stress --west
```

The game includes the fitted geometry. Rebuild the scan intermediates only after changing the source models or their simplification. Blender 5.0.1 and NumPy were used for this bake. After any change to the main coastal survey, run the last three commands again. The fitter reads the quantized bed.

```sh
python3 tools/ground-sources.py --bluffs
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/bluff_mesh.py
python3 tools/coast.py
python3 tools/fit_bluffs.py
tools/godot --headless --editor --import
```

## Traverse Sundial Canyon

The regular `sundial` suite checks roadbed relief and the swept vehicle clearance at 3 m intervals for two seeds, drives two sample routes with the wheel solver and verifies that cuts stop at the substrate. Use the following before changing a grade, handling or rock placement. Each direction drives all six vehicles on all 13 trails using the same controls, suspension, obstacles and sand transport as a player. The return run changes seeds as well as direction.

```sh
tools/godot --headless -s tests/sundial.gd -- --stress
tools/godot --headless -s tests/sundial.gd -- --stress --reverse
tools/godot --audio-driver Dummy --disable-vsync --resolution 1600x900 -s tests/bed_match.gd
tools/godot --audio-driver Dummy --disable-vsync --resolution 1600x900 -s tests/terrain_arrays.gd
```

## Measure performance

After importing with `tools/check`, close other heavy applications and run on a graphical desktop.

```sh
tools/benchmark --output build/reference.json
tools/benchmark --compare build/reference.json --output build/candidate.json
tools/benchmark --long-room --soak-seconds 300 --output build/soak.json
tools/benchmark --cpu-only --max-tick-ms 24
tools/benchmark --preset performance --output build/performance.json
tools/benchmark --present --output build/display.json
tools/benchmark --cycle --horizontal --output build/cycle.json
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 --disable-render-loop -s tests/split_profile.gd
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 --disable-render-loop -s tests/sky_views.gd
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 --disable-render-loop -s tests/terrain_visibility.gd
```

The default graphics run uses the existing balanced scale. The optional `--preset native` and `--preset performance` exercise actual menu choices. Use `--horizontal` for top and bottom views or `--cycle` to measure a moving sky. Comparisons require matching options.

By default the renderer draws every frame offscreen to measure available throughput. With `--present` the same script swaps each measured frame onto the current display. An operating system or display can cap this rate even with VSync disabled. The JSON records the reported refresh rate and VSync mode for these runs. Compare them on the same display. Both paths report median duration and the percentage of frames that took longer than 20 ms. This distinguishes persistent misses of a 60 Hz target from isolated hitches while allowing some scheduling jitter. Neither path measures input-to-photon latency.

The split profile freezes both riders after 144 ticks. It measures the original shot, isolates rendering passes, then restores the shot. Compare draw calls, primitive counts and frame times. GPU time can be unavailable on Metal. The frame measurements include the wait between forced draws. Add `-- --quick` for only the full shot or `-- --wash --horizontal` for stacked views in the ford. Set `SLIPCREST_CAPTURE` to an existing directory plus a PNG filename. The sky check returns to daylight after visiting each preset. Set `SLIPCREST_SKIES` to an existing directory to keep the six frames.

The terrain visibility check uses the production terrain shader and compiles a second copy with its view rejection disabled. Each of six camera poses runs in solo, vertical split and horizontal split. It freezes moving props and shadows and excludes temporal indirect lighting. Hiding the terrain must change each layout's chase image. A mismatch over one 8-bit level anywhere, or a mean difference over 0.0001, fails. Set `QA_SURFACE` to an existing absolute directory to save failing pairs. Repeat with `--rendering-driver vulkan` before `-s` on machines that support both renderers.

The CPU probes time full-lock drifting, a rutted bowl and one client receiving nine simultaneous drifters at 30 Hz. The last probe queues 100 ms of traffic before releasing 27 poses. Its 250 local ticks exclude generating the other vehicles’ motion. Add `--long-room` to repeat with 720 ticks and 1,620 packets, then check that all unsettled sand comes to rest. CI uses a generous regression ceiling for shared hosts. A 120 Hz simulation has 8.33 ms per tick on the target device.

The graphical run checks track ownership across texture-array wraps and compares moving dune shadows, then measures a fixed 1920 × 1080 window with VSync disabled. Use `--driver vulkan` or `--driver metal` where supported. The garage uses its own automatic scale. Solo, split and 98 mph sand rail runs request 85% scale. The test warms each view for 24 draws and advances two 120 Hz steps per ride frame. Timing includes scene updates and rendering, with a GPU sync at the boundaries. Average FPS describes throughput in this scripted run. The 1% low is the reciprocal of the mean duration of the slowest 1% of frames. A spike exceeds both 33.34 ms and twice the median.

The JSON records peak draws and primitives, CPU and frame percentiles, and memory counters. Godot’s static memory counter excludes the managed heap. The debug build samples .NET heap size and full collection counts at each scene boundary without forcing collection. Subtract the starting `managed_allocated_mib` and `page_loads` counters from their final values to measure allocation volume and reloads of edited terrain pages. A soak repeats the six-second full-lock input over the same changing ground for the requested number of simulation seconds. It checks heap, texture, resource and terrain growth after a warm pass. Use the same hardware, renderer, settings and duration for comparisons. The command flags p95 increases over 25%, 1% low drops over 30%, draw increases over 15% and spike counts above twice the reference plus three. Retest borderline changes with the machine idle.

`tests/ride_quality.gd` checks the six chassis, independent tire pressures, damper travel, dyno comparisons, optional failures and service, slow-device calibration, packet ordering, remote sand volume and correction safeguards. For a visual check, watch the workshop tires stay planted through the compression test, then drive the MX into a turn and brake. Hips and shoulders should respond to load while hands and feet stay attached. Try split screen and helmet view with camera movement disabled.

## Continuous sand deformation

Run `tools/godot --headless -s tests/dynamic_sand.gd` to compare the sand rail coasting, rolling on the throttle, accelerating hard and reversing. The test measures the rear contact immediately after the cut, then samples the settled line. Eight powered passes repeat the original line with no brake or drift inputs. Each pass uses the same ground samples after settling. A separate test rolls the same tire slowly across level floors 0.5, 2, 5 and 10 metres below the original surface. Check the moved volume, fresh cuts, parked wheels and discontinuities alongside the existing repeated passes and burnout.

For a driving check, cross loose sand in Launch Valley without braking. Watch **RUT** above the odometer as you coast, accelerate, then return along your own line. Cross the bank sideways and let it settle. With the front brake held at rest, steer a standing burnout in an arc. The camera should keep the selected view.

For multiplayer, `tests/friend_pose.gd` places a rider on a shared floor 16 metres below the survey. The receiver accepts the matching pose, rejects a false depth and rejects the same underground position on untouched sand. `tests/room_state.gd` checks the revision on live and historical sweeps. It also restores a single camp patch containing a 16-metre pit, a 3.5-metre bank and a 25 mm groove. A malformed height must leave the receiver’s ground untouched. `tests/prediction.gd` checks the guest depth display during delayed and repeated input.

### Water and delayed tracks

Run `tools/godot --headless -s tests/ford_dynamics.gd -- --stress` for a repeatable run on a level deformable bed. It checks coasting, maximum braking, a steering reversal and a brake release. Wheel speed matches chassis speed at entry. Depth −1 is the dry reference, 0 is the saturated edge and positive depths are metres above the untracked bed. The six-rig run has 432 drives. A separate sweep of 324 neutral-rider stops varies entry speed, tire and depth on the bike and two quads. Stop distance measures deceleration to 3 m/s to exclude automatic reverse. The short suite runs 42 drives.

Run `tools/godot --headless -s tests/sediment.gd` to check submerged fall speed, entry drag, wind shelter, seam mass and saving while material is still moving. `tools/godot --headless -s tests/ford_sync.gd` measures 220 ticks of real throttle and brake input. It compares depth at the driver's rear contact on the two beds, then repeats the comparison at the same stroke age, allowing for four-tick batches and a controlled transport delay. The stall case delays a packet by 100 ms and holds later packets in order. The suite checks the volume aloft and in the bed before and after release. It also exercises empty steps, roster changes and the separate historical path.

With a compatible loopback relay, run `SLIPCREST_TEST_WASH=1 tools/check-copper-rooms room_ride room_camp`. The camp test samples live depth throughout a burnout and again after moving clear, saving, joining and reconnecting. It measures a real local socket route. Network conditions over the internet will differ.

The sediment suite also compares 2,849 trajectories against an independent 30,720 Hz midpoint integration. Over one submerged 30 Hz step, maximum distance error measured 0.234 mm and maximum velocity error 0.00436 m/s. This measures numerical agreement for the assumed drag law. It does not validate the parameters against a field experiment. The sweep covers diameters from 2 to 8 mm, elevations from −90° to +90° and initial speeds through 25 m/s.

Run `tools/godot --headless -s tests/ford_sync.gd -- --stress` for the UTV, rail and truck on the strand and in peat as well as the wash latency and stalling cases. The test checks mass, delivered contacts, active and settled cut, network errors and clearance between the truck tread and its trench.

### Water motion and replay

Run `tools/godot --audio-driver Dummy --disable-vsync --resolution 1536x864 --fixed-fps 30 --disable-render-loop -s tests/shore_wake.gd`. Repeat with `-- --light`. Two riders drive the ocean and the creek simultaneously. The test reads the HDR impulses, moves each camera through a grid boundary, checks combined and separate views, switches terrain detail, pauses and rewinds, then restores the live state. Run with `--rendering-driver vulkan` before the script option to check Vulkan separately.

Run `tools/godot --headless -s tests/wake.gd` for a real rail slide and a synthetic 40-wheel saturation test. The latter times the C# history sampler and packing loop. It excludes the engine transfer and GPU work. For a rendered slide, set `SLIPCREST_CAPTURE` to an existing output directory and run the following.

```bash
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 \
  --fixed-fps 30 --disable-render-loop -s tests/wake_view.gd -- --inspect --low
```

Use `--split`, `--light`, `--performance`, `--night`, `--afternoon`, `--over` or `--follow` to change the shot. The test reads the actual HDR field, checks the three signals, seeks before entry, rewinds to an exact captured frame, draws another paused frame and restores the live field byte for byte. It changes terrain detail and checks expiry. The first clear sample can be a brief hop. Frame percentiles include four 120 Hz simulation steps per display frame. The matched 60 Hz transit in `tests/wash_view.gd` uses two.

### Race the ford against the bank

`tools/godot --headless -s tests/heron_fork.gd -- --stress` runs both lines at three throttle settings with all six stock vehicles on seeds 0, 412 and 999999. The 86% and 96% inputs lift on water entry. The full-throttle pass stays open to the checker. The steering fixture reads velocity, heading and yaw rate. Each run must hit the correct four gates, touch water only on the blue line and coast another 76 m without a crash. The regular suite also checks menu selection, misses, timing, unranked recovery, ghosts, records, grid spacing and room invitations.

Run the following with a real graphics driver. Use `--horizontal` in place of `--split` to stack the views. Omit both for solo. Add `--bank` to put P1 on the dry route. Set `SLIPCREST_CAPTURE` to an existing directory to keep stills from the menu, approach, ford, exit and result.

```bash
tools/godot --audio-driver Dummy --disable-vsync --resolution 1920x1080 \
  --fixed-fps 30 -s tests/heron_view.gd -- --menu --split --inspect
```

`--inspect` tests the mesh and material, exact pause and rewind, reduced motion, pose restoration and cleanup. With the local relay paths set, `tools/check-copper-rooms room_heron` exercises a host on the ford, a guest on the bank, a late spectator, the standings and a rematch with the routes reversed. Keep the real socket test at wall-clock speed.

## Sand rail and menu checks

Run `tools/godot --headless -s tests/rail_slide.gd` to start a six-second sand rail run at 98 mph. After 34 simulation ticks, keep full throttle, drift and full steering held together through the rest of the run. The test verifies that tracks stay near the driven path, displaced sand retains its volume and the queue of unstable sand cells shrinks after release. It then runs two loaded slides over the same excavated bowl. The report lists median, 95th and 99th percentile tick times in microseconds. Compare runs on an idle machine. The timing depends on the hardware. The assertions verify wheel travel, high-frequency vibration, hard landings, resets and tile seams.

For the same input on a keyboard, hold **W**, then press and hold **Shift** and **D**. The `tests/bindings.gd` suite also checks the combination after rebinding the throttle.

Run `tools/godot --disable-render-loop --fixed-fps 30 --audio-driver Dummy -s tests/copper_entry.gd` on a graphical display for 23 checks of controller navigation through the mode grids, ride setup, Workshop, in-ride menus and return to the main garage.

## Open Desert validation

The 135 checks in `tests/open_desert.gd` cover signed tile seams, keyboard navigation of the solo and split-screen modes, preferences, adaptive graphics, spray detail, travel, a powered tow, service, daily and salvage rewards, race ordering, tag and infection ownership, stunt scoring and a spectator disconnect. The launcher suite covers bounded network retries and separate archive, network and self-test errors.

Run `tools/godot --headless -s tests/crowd.gd` to time 250 local physics steps with nine simulated peers at 30 Hz. Optionally set `SLIPCREST_P95_MS` to enforce a machine-specific budget. It omits rendering and the cost of simulating the other nine machines.

With a test game relay bound to loopback on port 18765, run `tools/godot --headless --max-fps 120 -s tests/room_ride.gd` followed by `tools/godot --headless --max-fps 120 -s tests/room_camp.gd`. The latter creates a private camp in the ignored build directory, restores the pit, measures a guest tire crossing it, then interrupts and reconnects the guest.

For a matched motion capture, run `tools/godot --audio-driver Dummy --fixed-fps 30 --write-movie "$PWD/build/ride.avi" -s tests/ride.gd` from a graphical session. The script exercises the original solo S-turn, then two split layouts. Check all three flight times, camera clearance, hand and foot contact, crashes, and the engine log. Fixed-rate movie capture is unsuitable as a frame rate benchmark.

## Reference checks for v0.27.0

| Suite | Checks | What it exercises |
|---|---:|---|
| `tests/check.gd` | 133 | Wheel contacts, sand transfer, controls, steering in flight, four jumps, brake and chain alignment, ridge parking, dust, collision impulses, recovery and device changes |
| `tests/dynamics.gd` | 85 | Four original vehicles, tuned parts, wheelies and stoppies with verified axle clearance, controlled rebound, scarred landings and cage impacts |
| `tests/integration.gd` | 44 | Seed changes, workshop persistence, independent equipment, crash handoff, pausing, reposing a new rig mid-fall and two-player recovery |
| `tests/sand_lab.gd` | 36 | Seeded terrain, tread shapes and displaced volume, seams, gust motion, downwind drag, airborne volume, changing banks, landing and impact particles |
| `tests/power_turn.gd` | 58 | Partial versus full throttle on six machines, steering at speed, lifting to recover, Freestyle scoring, outside banks in both directions, settling and sand volume |
| `tests/handling.gd` | 161 | Loose, firm and compacted sand, power delivery, steering, assisted roll, clump breakup, two virtual gamepads, powered slides, transitions, scoring, broadside catches and two simultaneous descents |
| `tests/living.gd` | 57 | Seeded placement, both viewport orders, eviction, all drops, pillar and arch clearance for six vehicles, wildlife, storms and cleanup |
| `tests/hunt.gd` | 63 | Six hits and escapes, recovery, attack timing, packet validation, split-screen toggles, vibration curves, cue routing and cleanup |
| `tests/audio.gd` | 260 | Vehicle-specific intake, midrange and high RPM, exhaust waveforms, turbo pressure, load, V8 attacks, source format, splice continuity, timing, independent buffers, generator lifetime, shifting, impacts, pause and mute |
| `tests/drivetrain.gd` | 106 | Tire pressure, rotor and clutch response, air pitch, soft ground, bogging and extraction |
| `tests/towing.gd` | 40 | Attachment limits, momentum transfer, strain, release and towing each vehicle |
| `tests/sand_motion.gd` | 26 | Loose pockets, moving banks, erosion, local weather after loading a full map and shared particles |
| `tests/sessions.gd` | 59 | Save migration, file damage, hot and archived patches, legacy terrain, moving fronts and wind round trip, controller ownership and both rescue roles |
| `tests/power.gd` | 126 | Six stock and Race launches, manual clutch, rev protection and turbo response |
| `tests/playground.gd` | 41 | Sprint, climb, drag, freestyle, following a rider, course editing, medals, saves, extended tows |
| `tests/district.gd` | 49 | New locations, grading, light transitions, spinning tire collapse and jumping |
| `tests/freeride.gd` | 77 | Rear balance, brake recovery, loop-outs, both signs of all three rotation axes in both modes, four scored landings on Wall Run |
| `tests/traction.gd` | 67 | Throttle snap, clutch dump, soil response, tire choice, brake bias, moving and stationary burnouts and traction recovery |
| `tests/roost.gd` | 27 | Powered ejection, travel, deposition, volume balance, stationary front tire and particle response |
| `tests/chase.gd` | 36 | Climb angles and visibility in all layouts, two chase modes, orbit, recovery, tow and flip stability |
| `tests/hill_drive.gd` | 25 | Snap versus gentle throttle, rising speed during slip, grip recovery on a grade and brake priority |
| `tests/hill_spray.gd` | 21 | Visible uphill roost at 20 and 60 fps, both directions of a powerslide and wheel contact selection |
| `tests/digging.gd` | 29 | Long burnout, conserved airborne and settled material, front axle pivot, curved tracks and breakout |
| `tests/strata.gd` | 54 | Wet and dry contacts, persistent buried floors, legacy saves, clump skipping, volume and widening slides |
| `tests/living_sands.gd` | 78 | Bank failure, gust velocity, boost and wear, build recall, two rider logs, five room activities, camp save, restore and reduced-detail transfer |
| `tests/day_cycle.gd` | 48 | Sunrise to moonlight, moving cloud coordinates, lighting transitions, shared weather, pause and clock wrap |
| `tests/stance.gd` | 71 | Grip and boot contact, fixed limb lengths, jump posture, braking, landing, detached replay transforms, rider mesh dimensions, printed kit and independent wear |
| `tests/hardware.gd` | 48 | Wheel and brake phase, joint travel, scale, coatings and material response on all six machines |
| `tests/mx450.gd` | 36 | Wheel radii for each tire kit, steering and fork travel, shock mounts, paint reset, dust and lights |
| `tests/avalanche.gd` | 42 | Bank pressure and direction, dry scour and damp impacts, thin-ridge collisions, runout, an opposing slope, conservation and restoration mid-slide |
| `tests/sport_detail.gd` | 35 | Utility accessories, rail and sport quad trim, per-player paint, wheel dimensions and tire sets |
| `tests/heavy_detail.gd` | 22 | Imported UTV and truck surfaces, printed panels, lighting, paint isolation and swept tire clearance |
| `tests/tuning.gd` | 190 | Saved parts, rated power, throttle response, pull, launch acceleration and wheelspin |
| `tests/steer_response.gd` | 48 | Controller input, front axle angle, changing direction at speed and drift adjustment |
| `tests/dynamic_sand.gd` | 114 | Fast trenches, loose berms, slide volume, repeated passes and reload |
| `tests/friend_link.gd` | 44 | Loopback transport, code validation, acceptance, sequencing and disconnects |
| `tests/friend_lobby.gd` | 81 | Keyboard and controller entry, requests and invite layouts |
| `tests/friend_pose.gd` | 130 | All vehicle snapshots, malformed packets, no extra cuts and visible roost |
| `tests/updates.gd` | 64 | Mandatory startup check, controller and keyboard, offline relaunch, retry, rollback, version ordering, standalone feed and peer warnings |
| `tests/bindings.gd` | 25 | Physical key presses, controller button swaps, saved layouts, split ownership, invite digits and prompts |
| `tests/prediction.gd` | 13 | Two nearby rails, relative spacing, delayed and skipped packets, immediate input, correction size, terrain pacing, exact patch equality and connection stalls |
| `tests/relief.gd` | 23 | Correlation across former repeat distances, physical ridge heights, repeatability, desert seams, buried surface and suspension response on all six vehicles |
| `tests/distant_tracks.gd` | 9 | Filtered ruts, raised berms, archived patches, negative coordinates and shared edges |
| `tests/shared_ground.gd` | 39 | Powered bank replay, both riders crossing the same dig, byte comparisons, tow force, collisions, resets, pause and lost batches |
| `tests/room_state.gd` | 39 | Full-room wheel sampling, directory selection, spawn bounds, full room, stale IDs, invalid frames, teleport and cleanup |
| `tests/friend_ride.gd` | 30 | Two game instances, launch, motion, pause, disconnect and restoration |
| `tests/relay_link.gd` | 21 | Invite and match number validation, approval, protocol versions and exits |
| `tests/swaps.gd` | 35 | Solo and split screen changes, cancellation, upgrades and world continuity |
| `tests/terrain_response.gd` | 39 | Sideways touchdowns, flank impacts, loosening a packed line and conserved volume |

On the Launch Valley start grid the reference test spins the wheels for eight seconds and lets the terrain settle another seven. Maximum settled pit depths were about 20.0 inches for the MX and 19.6 inches for the utility quad. The corresponding banks were 7.5 and 11.8 inches high. Each machine then drove out. A separate MX dig measured 26.3 inches at the rear contact after eight seconds and 37.6 inches after 24 seconds. Seven seconds of settling left a 27.2-inch pit. The absolute volume error must be below 0.00001 cubic meters while all modified patches are resident. During an air-control check the assisted line must move laterally by more than 4.6 feet after one second. The ballistic line stays within six inches of the original heading.

## Gaming Mode updates

`tools/check` runs `python3 tests/steam-updates.py` in temporary homes with a synthetic game and download service. Check the successful handoff, corrupt archives, cancellation, offline use, downgrade refusal and rollback after a bad launch or changed shortcut. The Linux release job also runs `bash tests/steam-install` against the actual release archive, a temporary Steam account and saved data. It checks the installer, then stages the same archive and runs its game probe through the updater.

On SteamOS, start a managed 0.24.0 or newer copy with a newer stable release available. Try pressing A before the check finishes. Verify that the garage stays blocked. B should exit to Steam. Disconnect and relaunch to verify that a previously confirmed update is remembered. Reconnect, retry, download and restart with A. Confirm the controller still works, artwork is intact and saved sand and settings remain. Disconnect again on the current version and check that local play starts while Internet play requires a fresh check.

## Handling and multiplayer checks

Use `tools/godot --headless -s tests/prediction.gd` for a repeatable test of two riders driving side by side at 120 Hz. The test varies delivery time in both directions and skips periodic packets. Watch the largest position correction before smoothing, the change in movement per tick, gaps in motion and the number of soil steps in a rendered frame. Compare all terrain bytes once the final batch arrives. This test excludes GPU rendering, so also run the graphics check below and a real ride with both games updated.


On seed zero, drive straight on Salt Flats with all-terrain tires and automatic gears. Compare the time to 60 mph with full throttle from rest. Times below are simulated seconds. On Launch Valley sand, expect greater wheelspin and slower starts.

| Vehicle | 0.13 stock | 0.14 stock | Race build + Unlimited |
|---|---:|---:|---:|
| MX 450 | 3.13 | 2.83 | 2.50 |
| ATV 700 | 3.73 | 3.17 | 2.56 |
| Sand Rail 1600 | 3.36 | 2.84 | 2.78 |
| Dune Twin 350 | 3.04 | 2.67 | 2.25 |
| Turbo UTV | 3.45 | 2.97 | 2.76 |
| Trophy Truck | 3.48 | 2.98 | 2.83 |

On a level deforming lane, a 75 mph entry followed by 1.7 seconds of full steering and throttle changed the velocity direction by 39.1° across the six vehicles, up from 25.8°. With the rear brake, mean peak sideslip at half and full stick was about 20° and 31°. The sand tests prescribe wheel loads on a soft bed. At 49 mph with 17.9 mph of lateral slip and the same tread overspeed, the mean settled cut changed from 5.2 to 8.5 inches and moved 2.4 times the volume per unit distance.

Start the GriffLab game relay on localhost port 18765 and run `tools/godot --headless --max-fps 120 -s tests/room_ride.gd` to exercise real room creation, browser selection, ten game instances, matching landmarks and rock boundaries, a full-room rejection, creator departure during a tow, a paused selection, a replacement, room invitations, countdown, live scores and spectators. The optional `-- --internet` argument uses an unlisted production ride. This uses twelve connections during the run, so respect the relay opening limit.

To exercise the private pair service on one machine, run `tools/godot --headless -s tests/friend_ride.gd -- --internet`. This opt-in test opens a real invitation and compares the match number before accepting. Routine CI needs no relay.

For a two-machine check, follow [Ride with a friend](FRIENDS.md). Use Star Pass with a Turbo UTV and an MX 450. Confirm the two screens have independent views and the other rider's tracks, dust, engine, bearing and position update during a turn. Have the MX dig a stationary rut and drive one UTV tire through it. Bump at walking pace, stop within 30 feet and attach the tow strap. Check the tension on both screens, then release from the other machine. Swap from the UTV to a Sand Rail in the pause menu. Check the other screen for the new rig and a continuous ride. Leave the ride and confirm that both garages recover their prior settings.

## Fleet comparison

Run `tools/fleet-preview` after import. Each of six rides uses seed zero in Launch Valley at 120 simulation ticks per second. Each four-second sequence starts from rest. At frame 16 the rider holds both triggers and at frame 50 releases the brake. A short turn loads the sidewall. Front and rear three-quarter angles show the suspension and roost before the standard chase view takes over. The resulting 24-second, 30 fps film is `build/Fleet.mp4`. Repeat on another checkout with the same script. Match frame times and inputs because the altered sand can change the distance traveled.

## MX launch review

Run `tools/mx-preview` after import to generate `build/MX-Launch.mp4` with FFmpeg and the game mixer. `tests/mx_launch.gd` holds both triggers, turns slightly, releases the brake, rides over the first lip and coasts into the landing. It records 240 frames at 30 fps. A side angle shows the rear wheel digging and a second angle shows the landing. The two other sections use the standard chase camera. Check the logged depth, airtime, distance and crash count on each run.

Use seed zero at Launch Valley in daylight. In a stopped burnout, the jet must start at the loaded rear tire and the front should stay quiet. Release the brake, ride the first lip and use Replay / Photo. Scrub through the same instant twice and verify the same spray appears at the same position. Check both split layouts, pause, rewind and return to live play. On a second pass inspect the banks left by the first rider. The spray is recorded at up to 30 Hz. The track bed and weather stay at the paused instant.

## Repeat a rescue

After importing, run `tools/rescue` with graphics and FFmpeg. It records `build/Tow-Rescue.mp4` at normal speed and `build/Tow-Rescue-half.mp4` for contact review. The lead rail takes up slack and the quad climbs out, trailing loose sand. After the flags, the script detaches, pauses, switches split layout, swaps roles and repeats. Both drivers must cross with the trailer attached and pass the 30 ft gate. Verify the near flag fades for the passing camera, the other viewport retains its field of view, and the game resumes normal chase framing at speed. The packaged `--verify` run also takes the rail and quad through a rescue.

## Reproduce a slide

The handling suite isolates the production contact solver on level ground. It starts a turn at 45 mph with 72% throttle. Holding the rear brake for 1.24 seconds during the turn moves more sand on every vehicle. The suite compares chassis heading with the direction of travel to check slide angle and recovery. On the MX and utility quad it also transitions from braking to power, reverses steering, awards Freestyle points and tests release. Two virtual pads take matching corners with only the second tapping A for 26 physics steps.

With the same MX inputs, the reference run peaked at 12.3° on firm ground and 28.6° on loose sand. In a separate steering trial starting at 74 mph with 84% throttle, the direction of travel changed by 25.5° at half stick and 40.8° at full stick in two seconds. These values are measured outcomes.

In a separate test, the bike starts with 2.2 mph forward motion, a preset sideways velocity and no steering or lean. On loose ground it recovers at 9 mph sideways. At 22 mph sideways it cuts a channel about seven inches deep and tips. On firm ground it recovers from the same fast skid. Those speeds describe specific trials. The outcome depends on the terrain, vehicle and tire load.

Run `tools/handling` after `tools/check` to record the in-game examples to `build/handling/handling.mp4`. The first run starts at 54 mph on Wild Dunes seed 275251 and holds a hard turn. The next run starts from rest and applies a roll input for 56 physics steps after takeoff. The pair of controlled skids starts at 11.3 seconds, followed by the Dune Twin digging out and a bike crossing its line at 16.2 seconds. Use the raw movies in the same directory to inspect the full recovery and second pass.

## Check lighting and deformation on the GPU

Run `tools/godot --audio-driver Dummy --script tests/terrain_arrays.gd` with graphics enabled. The 151 checks cover shared split-screen uploads and release, guest corrections, terrain shading and per-view elevation, packing and buried floor data across seams. Two cameras visit different patches with the same wrapped coordinates. A dense second window then forces an independent allocation and verifies that the first view retains its track. A GPU test fills unused layers with a deep cut, then samples 56 positions across a 280 m row. Only the two assigned tracks should appear. Use **Weather → Day cycle** for the moving sun and check an open ridge from both sides. In the helmet camera, neither rider should see their own shoulder guard in the middle of the screen. For a landing check, ride Launch Valley at full throttle, brake after the second jump and inspect both the contact points and the recovery in Replay / Photo.

## Review the rendered game

With graphics hardware and FFmpeg, run `tools/capture`. This creates snapshots, four raw gameplay captures, `build/Slipcrest.mp4` with sound, a silent half-speed version, a short GIF and a contact sheet. The video uses real game code with scripted controls, four physics steps per 30 fps movie frame. Movie Maker timing does not measure interactive performance.

- **0–4.5 seconds** — The MX raises the front wheel under power, then raises the rear while braking. Check the tire gaps, fork travel, rider posture and contact shadows.
- **4.5–27 seconds** — The garage changes tires and riders before a solo and split-screen descent on seed 074105. Check the paddle geometry, steering, gauges, distant ridges and both split orientations.
- **27–45.9 seconds** — High Divide and the utility quad excavation. Sand should move from the tire to the bank and keep settling after the rider releases the controls.
- **45.9–56.4 seconds** — Holding the nose down over the first crest triggers a crash. Check initial separation, the rider following the surface, independent motion of the bike, then the transfer back to a seated rider.
- `build/media/ride.avi` retains the same Launch Valley inputs as the 0.2.0 rehearsal for comparison. The simulation has changed, so the trajectory may differ slightly.

For a targeted shadow and wind check run `tools/godot --audio-driver Dummy -s tests/wind.gd` with a 1920 × 1080 framebuffer. This reproduces the Wild Dunes hillside on seed 275251, five seconds into a top and bottom ride. It compares nearby and distant shading with the sun shadows disabled. It also checks that an unchanged clock freezes dust and that advancing the gust moves dust in each view. Inspect `build/Wild-Dunes.png` for any recurring bands or abrupt changes of detail. The test also isolates terrain shadows in a fixed sunlit patch in Launch Valley, shifts the terrain grid under a stationary camera and verifies the foliage texture has mipmaps.

Run the packaged game with `-- --verify` to exercise all three layouts. Add `--headless` before the first `--` to check embedded data without graphics. Confirm the process exits successfully and prints `SLIPCREST READY`. The probe starts each layout on fresh ground and checks takeoff, height and landing on both Launch Valley jumps. The first landing sits lower, so the probe allows 1.35 seconds of flight there and 1.2 seconds on the second jump. It does not load or change the player's preferences.

## Listen for repeats

After importing the project, run `tools/listen` with graphics, FFmpeg, Python 3 and NumPy. It captures the game mixer directly to `build/listen.wav` with fixed telemetry. The bike idles for six seconds, holds midrange until 12 seconds and holds 7,620 rpm until 22 seconds. It digs until 31 seconds, runs beside another identical bike until 40 seconds, then mutes. The step changes are intentional. Use `tools/capture` for ordinary acceleration, gear changes and landings.

The test checks for generator underruns, silent gaps, clipping, a working mute and separate stereo channels. It measures the normalized autocorrelation of the first difference of each channel at delays between 0.65 seconds and four seconds, with enough overlapping audio for comparison. A value near one indicates the same recording playing again. This check can catch repeated background detail even in a steady engine note. The high RPM hold also fails if the loudest 15 Hz band accounts for 40% or more of the power in the median 200 ms frame. Listen as well to judge the timbre and transitions.

For an A/B test, use the same throttle, RPM, gear and speed trace for all six engines.

```bash
tools/godot --audio-driver Dummy --fixed-fps 60 --write-movie "$PWD/build/pulls.avi" -s tests/engine_pull.gd
ffmpeg -loglevel error -y -i build/pulls.avi -vn -c:a pcm_s16le build/pulls.wav
```

Check for zero mixer skips. Each engine gets nine seconds with two upshifts, sustained throttle, lift and a blip. The order is MX, ATV, Sand Rail, Dune Twin, Turbo UTV and Trophy Truck. The input trace is fixed while the mixer chooses different passages each run.

## Sandworm preview

Run `tools/godot --audio-driver Dummy --fixed-fps 30 --write-movie "$PWD/build/valley.avi" -s tests/desert_preview.gd` on a graphics device to ride through the opening at Launch Valley, startle a flock and scrub the recorded animation. Append `-- --split --sunset` for the paired ride. The check uses demo mode. Inspect the turn, legs, wingbeats, moving shadows, gaps between pillars and the return from replay.

Run `tools/godot --audio-driver Dummy --fixed-fps 30 --write-movie "$PWD/build/breach.avi" -s tests/breach.gd -- --escape` with a graphics device for a normal-speed escape. Substitute `--split` for paired attacks or omit the arguments after the script path for a single hit. Check the moving sand, the orange warning, jaw opening and closure, the crest of the arc and falling material. Seven checks cover contact, playback and removing the encounter during a ride. The optional room test also checks remote warnings, strike locations and live cancellation.

## Manual controller check

With Adaptive selected, roll at walking speed on level sand, then spin the tires with both triggers. Drive into uneven sand and land a jump. Check for a quiet crawl, a short fine buzz under wheelspin, speed-dependent texture, and a heavier landing. Compare Light and Strong. Confirm Off stays silent on landing and changing Shake leaves the selected vibration setting alone.

Select standard gamepad layouts in Steam Input. Pick Side by side and tune each vehicle separately. Have each player press A on their own controller. Hold RT on one only, then swap. Try RT + LT at rest and cross the other rider's tracks. Check the change in vibration as the tires load and unload. Confirm that pausing and selecting Vibration Off silence the motors. Change cameras independently, mark a new line, switch the split while paused and return to a marked start. Pause mid-fall, resume and press Y on just the fallen player's device. Reconnect a controller during a ride. Confirm the setups and seed survive Quit. Physical gamepad mappings, vibration, Remote Play latency and speaker playback require a hardware session.

## Freeride motion

Run `tools/godot --audio-driver Dummy --fixed-fps 30 --write-movie "$PWD/build/freeride.avi" -s tests/freeride_preview.gd --quit-after 610` and check the log for `Freeride preview completed`. Review the rear spray on brake release, rear-wheel pivot, rider separation and uphill framing. The last take starts at Wall Run. After the finish gate, wait for 17 consecutive airborne physics ticks (about 0.14 seconds) and pull back for 1.58 seconds. This skips the small hops on the approach. The bike should finish one straight backflip and touch down without a crash. The preview uses the production scene with shake disabled, scripted controls and fresh terrain between takes. The two rigs can overlap momentarily on ejection. A physical pad session is still needed to judge trigger feel and rumble.

## Speed and power

The following table records the v0.6.0 baseline. The new slip response changes launch times, particularly in soft sand.

Run `tools/godot --headless -s tests/power.gd -- --benchmark`. Copy the same test script to a v0.5.0 checkout to compare the original four models. Both use 120 Hz steps, stock tires and full throttle from rest. Flat results are horizontal speeds averaged over the last three seconds of 25 seconds on a level deformable surface. A machine can still be accelerating at the end. Launch Valley numbers are the peak horizontal speed during a separate 20-second run.

| Vehicle | Stock 0–60, seconds | Stock flat, mph | Race flat, mph | Stock Launch Valley, mph |
|---|---:|---:|---:|---:|
| MX 450 | 3.42 | 114.4 | 126.0 | 91.8 |
| ATV 700 | 4.12 | 111.8 | 123.4 | 86.9 |
| Sand Rail 1600 | 3.57 | 132.8 | 146.9 | 93.1 |
| Dune Twin 350 | 3.37 | 123.5 | 136.6 | 93.3 |
| Turbo UTV | 3.82 | 124.7 | 138.2 | 91.5 |
| Trophy Truck | 3.91 | 139.9 | 155.4 | 88.4 |

The standing half-mile event uses firmer ground and measures instantaneous speed at the gate. Expect different numbers there.

## Dune Playground video

Run `tools/playground` for a 30 fps recording of the workshop, a head-to-head climb, a replay, a sunset freestyle run and a night drive. The shorter `build/Slipcrest-060.mp4` shows three normal-speed excerpts. Run `tools/godot --audio-driver Dummy --fixed-fps 30 -s tests/replay.gd` after that for 16 additional rendering checks including tire shadows, the recorded ghost, restored spray on repeated seeks, a saved photo and split view restoration. Check both logs for renderer errors even if the assertions pass.

For a motion comparison, run `tests/ride.gd` under Movie Maker at 30 fps on both builds. The same Launch Valley inputs load the rear tire, accelerate toward the lip, relax the suspension during flight, compress it on touchdown and hand the camera back to chase view. Compare the first nine seconds at matching timestamps. Faster machines reach each phase earlier. With the same inputs the first MX flight increased from 1.32 to 1.60 seconds. Both captures kept grip and peg errors below 0.000001 m.
