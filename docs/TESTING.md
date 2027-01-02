# Testing Slipcrest

Run commands from the project root with Godot 4.7 .NET, .NET SDK 10 and Python 3. Set `GODOT` to the editor executable if the launcher cannot find it.

## Headless checks

```sh
tools/check
tools/check terrain gameplay
SLIPCREST_TEST_JOBS=1 tools/check multiplayer
```

With no arguments, `tools/check` runs every group. Choose from `core`, `vehicles`, `terrain`, `gameplay`, `multiplayer` and `presentation`. The runner builds, imports resources and starts a separate process per suite. Logs go to `build/<suite>.log`. The two LAN suites share a port and run one at a time. Core also runs the Steam update tests and the shipping probe.

After the first import, iterate on a single suite with a Debug build. Repeat the import after changing assets.

```sh
dotnet build Slipcrest.csproj
tools/godot --headless --script tests/simulation.gd
tools/godot --headless -- --verify
```

The probe must print `SLIPCREST READY`. Check the log for script errors and warnings even when Godot exits successfully. Run the same probe on the exported executable before distributing a build.

## Multiplayer sync

After import, run the independent latency cases locally. Each covers all six machines, both loss rates, jitter, reordering, a stall and late entry. They can run side by side. They do not open sockets.

```sh
tools/godot --headless --audio-driver Dummy --script tests/sync_link.gd -- 40
tools/godot --headless --audio-driver Dummy --script tests/sync_link.gd -- 120
tools/godot --headless --audio-driver Dummy --script tests/sync_link.gd -- 250
tools/godot --headless --audio-driver Dummy --script tests/sync_room.gd
tools/godot --headless --audio-driver Dummy --script tests/sync_flow.gd
tools/godot --headless --audio-driver Dummy --script tests/sync_clock.gd
tools/godot --headless --audio-driver Dummy --script tests/sync_records.gd
```

The room cases cover crossing tracks, fresh joins, a burst of lost frames for one observer, all 90 observer pairs, traffic and a full day cycle. The other scripts compare solo sand with one- and two-rider rooms, exercise delayed clocks and leader changes, and inject invalid terrain records. See [Multiplayer sync](MULTIPLAYER_SYNC.md#simulated-links) for the sampling method, percentiles and convergence checks.

For the longer room sweep, run `tools/sync-patterns` after import. It uses four silent workers and 20 seeds for each of the 36 combinations of rider, loss and latency. Each process handles at most 12 trials. Use `tools/sync-patterns --patterns 100 --jobs 4` for percentage-point resolution per combination. The run fails if more than 1% of any combination misses the deadline or any trial misses twice the deadline. To replay truck pattern 7 alone, run `tools/godot --headless --audio-driver Dummy --script tests/sync_patterns.gd -- 120 5 5 7 8`. The arguments give latency in milliseconds, loss percentage, model, first seed and exclusive end seed.

## Ground and tracks

Run `island`, `sand_lab`, `simulation`, `strata`, `contact_depth`, `ford_dynamics` and `tracks` after changing the survey, a material or the bed. `island` checks the survey, the tide and the way back to shore. `tracks` rides a piece of every track. Suites about one behaviour use the small synthetic grounds in `tests/fixtures`. For archive changes include `sessions`. After moving a start or a landmark, run `playground`, which checks that nothing solid stands in the way of a tow rescue. For changes to the contact order or wire format include `shared_ground`, `prediction`, `room_state` and `ford_sync`.

`surf_ride` meets small and big waves with all six machines, broadside and early over the top. After changing the waves run it with `swell`, and `sea_match`, which compares the picture with the physics.

After changing how the machines drive, or a number of one in `Handlings` or `Flights`, run `driving`, `driving_caged`, `full_gas`, `suspension`, `forces`, `dynamics`, `handling`, `slides`, `wet_slides`, `mud` and `water`. The first two turn, slide, spin, brake, flip and dig with every machine, and hold the stick over off a jump and all through the whoops, `full_gas` keeps the gas open up to 90 mph and asks what the front tires still carry and how wide a bend gets, `forces` looks for jumps in the forces. Compare the test track before and after. It prints how each machine starts, stops, turns, slides, climbs, jumps and lands, and whether anything throws it over. Name the parts, machines and grounds you want:

```sh
tools/godot --headless --audio-driver Dummy --script tools/test_track.gd -- turn drift climb kind=0,4 ground=sand,mud
```

After changing how machines meet solids, a shape in `Strewn` or a tire, run `hits`, `mine`, `landmark_ride` and `tracks`. `hits` rides every machine over and into stones of 4 to 30 inches and a log, fixed and loose, at up to 120 mph. It also parks them on a slope of stones and checks that riders online find the same stones in the same place.

After changing how trees break, fall, grow again or travel online, a wood in `Timber` or the order of records in `RoomStones`, run `trees` and `hits`. `trees` rides every machine into a usual pine, into one of the thickest, into a bush and over a trunk that lies. It fells trees all over the island to see that all of them soon rest, and checks when they stand again and that riders online find, see and hear the same.

After changing mud run `mud`, `digging`, `avalanche`, `rolling`, `water` and `ford_sync`. `mud` rides every machine over wet and damp clay, from there onto sand and dirt, and over wet forest floor. It prints how deep they sink, how long each way out takes and how far they turn. No machine may stay stuck.

After changing how water pushes on a machine run `water`, `ford_dynamics`, `swell`, `surf_ride`, `ford_sync` and `prediction`, and compare the towing tank before and after. It prints steady draft, lift and drag from 5 to 35 m/s, the speed at full gas, the way to a stop, the turning circle and what comes of a fall onto the water. Name the parts and the machines you want:

```sh
tools/godot --headless --audio-driver Dummy --script tools/tow_tank.gd -- tow drive stop turn fall kind=2,5
```

Use a window with a real graphics driver for these comparisons. Run them sequentially.

```sh
for suite in terrain_arrays sea_match shore_wake ground_detail replay; do
    tools/godot --audio-driver Dummy --windowed --resolution 1920x1080 \
        --disable-vsync --script "tests/$suite.gd" || exit 1
done
```

The first exercises the texture arrays. The second compares the waves in the shaders with those under the tires. The third compares water around two riders far apart and in replay. `ground_detail` renders every ground material and fresh ruts from close range. Set `GROUND_STILLS` to keep its pictures. `replay` checks ghosts, contact shadows and spray while scrubbing, then checks that both riders return to their live views. `grime_view` shows each machine clean, dusty, muddy, dried and rinsed. Set `GRIME_STILLS` to keep them and pass `close`, `machine=0,4`, `state=mud` or `sky=3` after `--` to choose views.

The `shaders` suite builds every shader without a renderer, and each kind of one that asks for a word with `#ifdef`. It fails where one asks for a direction without `unit()` or takes a root or power of something that may be below zero. `white_spots` looks at the result. It rides past every ground, tree, rock and wave with a low camera, counts pixels that are no number, below zero or without any colour before glow, and names the shader behind them. With `guard` it puts such pixels into the picture and checks that they stay as small as they are. `weather=6 second=262` looks at wet ground in the sun and `second=115` at the heaviest rain:

```sh
tools/godot --audio-driver Dummy --resolution 1920x1080 --script tests/white_spots.gd -- guard borders trails sea storm
```

`outlines` checks that the land keeps its shape while a rider comes closer. A camera looks at a mesa, a broken wall, a lava cliff, a quarry face, a crest and a river bank, and only the rings of the ground move in from 600 m to 20 m. It prints how far each outline lies from its final place and how far it moves from one frame to the next, in pixels of a 1080p picture. Then it looks down on whole places, a quarry, a pit, a canyon and a crater, under a light from the side, and prints which part of the picture looks different from each distance than from 120 m. That finds benches that fold inside a wall, where no outline moves. Name sights after `--`, add `both` to measure the lean mesh too, and `stills=folder` to keep pictures:

```sh
tools/godot --audio-driver Dummy --resolution 1280x720 --script tests/outlines.gd -- mesa lava both
```

`seen_through` looks at what a view from below or along a hill can get wrong. A stream that comes down towards the eye has to show its water above eye height too, in both water qualities, the low dust of a storm must not end at an upright line in the sky, and a cliff must have no gap where the fine ground tiles take over from the rings:

```sh
tools/godot --audio-driver Dummy --resolution 1440x810 --script tests/seen_through.gd -- stills=folder
```

The `passage` suite checks tunnels and landmark solids on plain functions. With `ISLAND_SURVEY` set to the folder of the baked island, it also checks every landmark on its own ground. The `strewn` suite checks where the rules lay loose pieces on a made-up coast that each is as solid as it looks, and that batches follow the cameras. The `landmark_ride` suite rides three machines through every tunnel, both ways, and over the jetty. A name after `--` keeps it to one landmark. `drifts` checks the sand that storms carry around the ship, and rides the ways over and through her. `mine` rides every way over and through the sheds of the mine and stops all machines on its roofs. `plane` rides up the lane, through the hull and around it, and jumps off the wing at several speeds. `bars` skims the sandbars of the north bay and the shortcut to Lantern Key flat out, wades back to the shore and checks that nobody rolls over the deep gaps. Run it after a change to how water carries a machine, and after every bake.

`island_view` takes pictures of a place from the saddle, from low down and from the air. Name places after `--` or give a position and heading.

```sh
tools/godot -s tests/island_view.gd -- "The Blow" 1376,-740,0
```

## Performance

```sh
tools/benchmark --cpu-only --long-room
tools/benchmark --preset balanced --places --output build/baseline.json
# After the change, on the same machine and driver
tools/benchmark --preset balanced --places --compare build/baseline.json
```

Use a quiet machine and keep the resolution, driver, preset and scenario flags identical. Compare tick and frame percentiles as well as average FPS. The CPU run includes full lock, a sand rail slide and a crowded room. The graphics run adds the garage, solo, split and drift scenes. `--places` adds the beach, river, dunes, mud and lava, and two places at once. Use `--horizontal` for stacked views, `--present` to include display swaps or `--soak-seconds 36` for a longer drift.

Subtract each scene’s before counters from its after counters in the frame budget report. `main_allocated_bytes` counts managed allocations on the calling thread. `managed_allocated_mib` counts all managed threads in whole MiB. `managed_mib` estimates heap use at the sampling instant. A stable heap can still hide allocations and collections. These counters exclude Godot’s native allocations.

### First use

The loading suite creates and releases machines under repeated young collections. To repeat with a small initial generation, run `DOTNET_GCgen0size=0x400000 tools/godot --headless --path . --script tests/loading.gd`. The swaps and sessions suites also check steady tick allocations, partial pause saves and reuse of clean track data.

After building, run `tools/garage-frames` and `tools/garage-frames --ride` separately on a quiet GPU. Each opens a silent 1440×810 window with a fresh private profile and renderer caches. Add `--native` at the end to test a switch to native resolution on ride entry. Use `tools/garage-frames --ride --downshift` to enter at native scale and switch to 92% after the first throttle, then exercise 97% after the creek and again before switching vehicles. This checks changes in anti-aliasing and shadows even when the GPU can sustain native resolution. System driver caches are unchanged.

The first sweep visits garage pages, start previews, map pins, both riders and paused vehicle swaps. The second drives through four water crossings, checks wake output and exercises cameras, weather, crashes, recovery and the sandworm. Each fails on a frame above 50 ms outside the loading cover or a new draw pipeline during a vehicle swap or the forced adaptive transition. Logs in `build/garage-frames.log` and `build/ride-frames.log` include verbose resource loads. Each FRAME row gives the longest frame. TRACE rows include every frame over budget or with draw or specialization compiles. Pipeline counts are canvas, mesh, surface, draw and specialization.

Input, process, scripted physics and draw (pre-draw to post-draw, including waits) are wall times in milliseconds. Main is scheduled main-thread CPU time on macOS and Linux. Setup and the first viewport’s latest CPU/GPU readings come from RenderingServer. They can lag and unsupported counters read zero. These times overlap. Pages and uploads count soil page loads and track atlas uploads. GC reports collection counts by generation (0/1/2) and total pause time. ALLOC gives main-thread bytes per frame, per scripted physics tick including the GDScript bridge, and per frame outside those ticks. All-thread allocation deltas are approximate. Memory snapshots report Godot native allocations, renderer memory and the managed heap separately.

## Sound and multiplayer

Run `tools/listen` with FFmpeg installed. It captures the game mix, checks for mixer skips, extracts `build/listen.wav` and runs `tools/check_audio.py`. Listen for gaps at gear changes, abrupt loops, clipping and stereo balance between riders. Check replay against the live mix.

To exercise real sockets without contacting a public room, point the harness at a local copy of the relay. Set `RELAY_PYTHON` if it needs its own interpreter.

```sh
GAME_RELAY=/path/to/game_relay/server.py tools/check-rooms
SLIPCREST_TEST_COAST=1 GAME_RELAY=/path/to/game_relay/server.py tools/check-rooms
```

The harness starts a fresh loopback server per case. `SLIPCREST_TEST_COAST=1` starts from other places and fills the room.

## Films

`tools/film` records a scene that drives itself and needs FFmpeg. The start, the inputs and the frame pacing are fixed, so the films of two builds can be laid side by side. `fleet` shows all six machines pulling away, `mx` an eight-second launch of the dirt bike and `rescue` two tow rescues in both split layouts. The film goes to `build/<scene>.mp4`.

```sh
tools/film rescue
```

## Artwork

`tools/artwork.gd` shoots the start picture (`assets/splash.png`) and the README and Steam tiles in `art/`. It rides a sand rail and a dirt bike along the red beach at midday, at the second when a wave breaks behind them, and prints the frame with the logo, one framing per shape. Run it again when the ground, the sky or the spray has changed. Name pictures at the end to take only those.

```sh
tools/godot --audio-driver Dummy -s tools/artwork.gd -- splash hero
```

The engine shows the start picture as its splash screen, and `src/ui/loading.gd` draws it in the same place, so only the bar appears when the game takes over.

## Before shipping

- Start from a cold launch. Check the cover, first ride, split screen, distant travel and return to the garage. Try a real pad for steering, vibration and reconnect. Unplug it once while the first ride loads.
- Mark a line, cut a rut, restart and reopen the game. Check the heading and track. Try rescue practice and verify that the original line still loads.
- Ford Fern River and ride into the surf in split screen. Watch a set curl over the reef at Blackreach from the beach, from the side and from below. Inspect wheel wakes and spray during replay, then resume. Let a machine sink and check that it returns to dry ground.
- Check the [package instructions](../README.md#build-and-release), bundled notices and the probe on each target. The Linux installer test in `tests/steam-install` uses an actual archive and temporary Steam data.
