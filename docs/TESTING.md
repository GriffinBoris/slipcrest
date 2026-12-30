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
```

See [Multiplayer sync](MULTIPLAYER_SYNC.md#simulated-links) for the sampling method, percentiles and convergence checks.

## Ground and tracks

Run `island`, `sand_lab`, `simulation`, `strata`, `contact_depth`, `ford_dynamics` and `tracks` after changing the survey, a material or the bed. `island` checks the survey, the tide and the way back to shore. `tracks` rides a piece of every track. Suites about one behaviour use the small synthetic grounds in `tests/fixtures`. For archive changes include `sessions`. For changes to the contact order or wire format include `shared_ground`, `prediction`, `room_state` and `ford_sync`.

Use a window with a real graphics driver for these comparisons. Run them sequentially.

```sh
for suite in terrain_arrays shore_wake ground_detail; do
    tools/godot --audio-driver Dummy --windowed --resolution 1920x1080 \
        --disable-vsync --script "tests/$suite.gd" || exit 1
done
```

The first exercises the texture arrays. The second compares water around two riders far apart and in replay. `ground_detail` renders every ground material and fresh ruts from close range. Set `GROUND_STILLS` to keep its pictures. `grime_view` shows each machine clean, dusty, muddy, dried and rinsed. Set `GRIME_STILLS` to keep them and pass `close`, `machine=0,4`, `state=mud` or `sky=3` after `--` to choose views.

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

## Sound and multiplayer

Run `tools/listen` with FFmpeg installed. It captures the game mix, checks for mixer skips, extracts `build/listen.wav` and runs `tools/check_audio.py`. Listen for gaps at gear changes, abrupt loops, clipping and stereo balance between riders. Check replay against the live mix.

To exercise real sockets without contacting a public room, point the harness at a local copy of the relay. Set `RELAY_PYTHON` if it needs its own interpreter.

```sh
GAME_RELAY=/path/to/game_relay/server.py tools/check-rooms
SLIPCREST_TEST_COAST=1 GAME_RELAY=/path/to/game_relay/server.py tools/check-rooms
```

The harness starts a fresh loopback server per case. `SLIPCREST_TEST_COAST=1` starts from other places and fills the room.

## Before shipping

- Start from a cold launch. Check the cover, first ride, split screen, distant travel and return to the garage. Try a real pad for steering, vibration and reconnect.
- Mark a line, cut a rut, restart and reopen the game. Check the heading and track. Try rescue practice and verify that the original line still loads.
- Ford Fern River and ride into the surf in split screen. Inspect wheel wakes and spray during replay, then resume. Let a machine sink and check that it returns to dry ground.
- Check the [package instructions](../README.md#build-and-release), bundled notices and the probe on each target. The Linux installer test in `tests/steam-install` uses an actual archive and temporary Steam data.
