# Validation

Run `tools/check` on a clean checkout. It imports all resources, runs four headless suites and verifies three riding layouts with the same probe used inside the release executables. The script fails on assertion failures, unexpected warnings and engine errors.

## Reference checks for v0.3.1

| Suite | Checks | What it exercises |
|---|---:|---|
| `tests/check.gd` | 120 | Wheel contacts, sand transfer, controls, steering in flight, four jumps, collision impulses, recovery and device changes |
| `tests/dynamics.gd` | 85 | All four vehicles, tuned parts, wheelies and stoppies with verified axle clearance, controlled rebound, scarred landings and cage impacts |
| `tests/integration.gd` | 41 | Seed changes, workshop persistence, independent equipment, crash handoff, pausing, reposing a new rig mid-fall and two-player recovery |
| `tests/sand_lab.gd` | 26 | Seeded terrain, seams, gust motion, downwind drag, airborne volume, changing banks, landing and impact particles |

On the Launch Valley start grid the reference test spins the wheels for eight seconds and lets the terrain settle another seven. Maximum settled pit depths were about 14.3 inches for the MX and 17.0 inches for the utility quad. The corresponding banks were 5.1 and 7.0 inches high. Each machine then drove out. The absolute volume error must be below 0.00001 cubic meters while all modified patches are resident. During an air-control check the assisted line must move laterally by more than 4.6 feet after one second. The ballistic line stays within six inches of the original heading.

## Review the rendered game

With graphics hardware and FFmpeg, run `tools/capture`. This creates snapshots, four raw gameplay captures, `build/Slipcrest.mp4` with sound, a silent half-speed version, a short GIF and a contact sheet. The video uses real game code with scripted controls, four physics steps per 30 fps movie frame. Movie Maker timing does not measure interactive performance.

- **0–4.5 seconds** — The MX raises the front wheel under power, then raises the rear while braking. Check the tire gaps, fork travel, rider posture and contact shadows.
- **4.5–27 seconds** — The garage changes tires and riders before a solo and split-screen descent on seed 074105. Check the paddle geometry, steering, gauges, distant ridges and both split orientations.
- **27–45.9 seconds** — High Divide and the utility quad excavation. Sand should move from the tire to the bank and keep settling after the rider releases the controls.
- **45.9–56.4 seconds** — Holding the nose down over the first crest triggers a crash. Check initial separation, the rider following the surface, independent motion of the bike, then the transfer back to a seated rider.
- `build/media/ride.avi` retains the same Launch Valley inputs as the 0.2.0 rehearsal for comparison. The simulation has changed, so the trajectory may differ slightly.

For a targeted shadow and wind check run `tools/godot --audio-driver Dummy -s tests/wind.gd` with a 1920 × 1080 framebuffer. This reproduces the Wild Dunes hillside on seed 275251, five seconds into a top and bottom ride. It compares nearby and distant shading with the sun shadows disabled. It also checks that an unchanged clock freezes dust and that advancing the gust moves dust in each view. Inspect `build/Wild-Dunes.png` for any recurring bands or abrupt changes of detail.

Run the packaged game with `-- --verify` to exercise all three layouts. Add `--headless` before the first `--` to check embedded data without graphics. Confirm the process exits successfully and prints `SLIPCREST READY`. The probe does not load or change the player's preferences.

## Manual controller check

Select standard gamepad layouts in Steam Input. Pick Side by side and tune each vehicle separately. Have each player press A on their own controller. Hold RT on one only, then swap. Try RT + LT at rest and cross the other rider's tracks. Change cameras independently, mark a new line, switch the split while paused and return to a marked start. Pause mid-fall, resume and press Y on just the fallen player's device. Reconnect a controller during a ride. Confirm the setups and seed survive Quit. Physical gamepad mappings, vibration, Remote Play latency and speaker playback require a hardware session.
