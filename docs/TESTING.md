# Validation

Run `tools/check` on a clean checkout. It imports all resources, runs 28 headless suites and verifies three riding layouts with the same probe used inside the release executables. The script fails on assertion failures, unexpected warnings and engine errors.

## Reference checks for v0.13.0

| Suite | Checks | What it exercises |
|---|---:|---|
| `tests/check.gd` | 130 | Wheel contacts, sand transfer, controls, steering in flight, four jumps, brake and chain alignment, ridge parking, dust, collision impulses, recovery and device changes |
| `tests/dynamics.gd` | 85 | Four original vehicles, tuned parts, wheelies and stoppies with verified axle clearance, controlled rebound, scarred landings and cage impacts |
| `tests/integration.gd` | 41 | Seed changes, workshop persistence, independent equipment, crash handoff, pausing, reposing a new rig mid-fall and two-player recovery |
| `tests/sand_lab.gd` | 36 | Seeded terrain, tread shapes and displaced volume, seams, gust motion, downwind drag, airborne volume, changing banks, landing and impact particles |
| `tests/handling.gd` | 161 | Loose, firm and compacted sand, power delivery, steering, assisted roll, clump breakup, two virtual gamepads, powered slides, transitions, scoring, broadside catches and two simultaneous descents |
| `tests/audio.gd` | 135 | Source format, splice continuity, timing, independent buffers, generator lifetime, shifting, impacts, pause and mute |
| `tests/drivetrain.gd` | 106 | Tire pressure, rotor and clutch response, air pitch, soft ground, bogging and extraction |
| `tests/towing.gd` | 40 | Attachment limits, momentum transfer, strain, release and towing each vehicle |
| `tests/sand_motion.gd` | 26 | Loose pockets, moving banks, erosion, local weather after loading a full map and shared particles |
| `tests/sessions.gd` | 58 | Save migration, file damage, hot and archived patches, legacy terrain, moving fronts and wind round trip, controller ownership and both rescue roles |
| `tests/power.gd` | 126 | Six stock and Race launches, manual clutch, rev protection and turbo response |
| `tests/playground.gd` | 41 | Sprint, climb, drag, freestyle, following a rider, course editing, medals, saves, extended tows |
| `tests/district.gd` | 45 | New locations, grading, light transitions, spinning tire collapse and jumping |
| `tests/freeride.gd` | 77 | Rear balance, brake recovery, loop-outs, both signs of all three rotation axes in both modes, four scored landings on Wall Run |
| `tests/traction.gd` | 67 | Throttle snap, clutch dump, soil response, tire choice, brake bias, moving and stationary burnouts and traction recovery |
| `tests/roost.gd` | 25 | Powered ejection, travel, deposition, volume balance, stationary front tire and particle response |
| `tests/chase.gd` | 36 | Climb angles and visibility in all layouts, two chase modes, orbit, recovery, tow and flip stability |
| `tests/hill_drive.gd` | 25 | Snap versus gentle throttle, rising speed during slip, grip recovery on a grade and brake priority |
| `tests/hill_spray.gd` | 21 | Visible uphill roost at 20 and 60 fps, both directions of a powerslide and wheel contact selection |
| `tests/digging.gd` | 29 | Long burnout, conserved airborne and settled material, front axle pivot, curved tracks and breakout |
| `tests/strata.gd` | 54 | Wet and dry contacts, persistent buried floors, legacy saves, clump skipping, volume and widening slides |
| `tests/day_cycle.gd` | 48 | Sunrise to moonlight, moving cloud coordinates, lighting transitions, shared weather, pause and clock wrap |
| `tests/stance.gd` | 63 | Grip and boot contact, fixed limb lengths, jump posture, braking, landing, detached replay transforms, rider mesh dimensions, printed kit and independent wear |
| `tests/hardware.gd` | 48 | Wheel and brake phase, joint travel, scale, coatings and material response on all six machines |
| `tests/mx450.gd` | 36 | Wheel radii for each tire kit, steering and fork travel, shock mounts, paint reset, dust and lights |
| `tests/avalanche.gd` | 42 | Bank pressure and direction, dry scour and damp impacts, thin-ridge collisions, runout, an opposing slope, conservation and restoration mid-slide |
| `tests/sport_detail.gd` | 35 | Utility accessories, rail and sport quad trim, per-player paint, wheel dimensions and tire sets |
| `tests/heavy_detail.gd` | 22 | Imported UTV and truck surfaces, printed panels, lighting, paint isolation and swept tire clearance |

On the Launch Valley start grid the reference test spins the wheels for eight seconds and lets the terrain settle another seven. Maximum settled pit depths were about 17.8 inches for the MX and 18.7 inches for the utility quad. The corresponding banks were 9.7 and 13.5 inches high. Each machine then drove out. A separate MX dig measured 20.9 inches at the rear contact after eight seconds and 36.1 inches after 24 seconds. Seven seconds of settling left a 25.3-inch pit. The absolute volume error must be below 0.00001 cubic meters while all modified patches are resident. During an air-control check the assisted line must move laterally by more than 4.6 feet after one second. The ballistic line stays within six inches of the original heading.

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

Run `tools/godot --audio-driver Dummy --script tests/terrain_arrays.gd` with graphics enabled. Twenty-six checks verify the sand scans, wind field, inner spacing, contact positions, gravel and foliage bindings and per-view origin after moving one rider. The other 20 checks read back elevation, packing and buried floor data from both views, including a seam and a full rolling-window wrap. Use **Weather → Day cycle** for the moving sun and check an open ridge from both sides. In the helmet camera, neither rider should see their own shoulder guard in the middle of the screen. For a landing check, ride Launch Valley at full throttle, brake after the second jump and inspect both the contact points and the recovery in Replay / Photo.

## Review the rendered game

With graphics hardware and FFmpeg, run `tools/capture`. This creates snapshots, four raw gameplay captures, `build/Slipcrest.mp4` with sound, a silent half-speed version, a short GIF and a contact sheet. The video uses real game code with scripted controls, four physics steps per 30 fps movie frame. Movie Maker timing does not measure interactive performance.

- **0–4.5 seconds** — The MX raises the front wheel under power, then raises the rear while braking. Check the tire gaps, fork travel, rider posture and contact shadows.
- **4.5–27 seconds** — The garage changes tires and riders before a solo and split-screen descent on seed 074105. Check the paddle geometry, steering, gauges, distant ridges and both split orientations.
- **27–45.9 seconds** — High Divide and the utility quad excavation. Sand should move from the tire to the bank and keep settling after the rider releases the controls.
- **45.9–56.4 seconds** — Holding the nose down over the first crest triggers a crash. Check initial separation, the rider following the surface, independent motion of the bike, then the transfer back to a seated rider.
- `build/media/ride.avi` retains the same Launch Valley inputs as the 0.2.0 rehearsal for comparison. The simulation has changed, so the trajectory may differ slightly.

For a targeted shadow and wind check run `tools/godot --audio-driver Dummy -s tests/wind.gd` with a 1920 × 1080 framebuffer. This reproduces the Wild Dunes hillside on seed 275251, five seconds into a top and bottom ride. It compares nearby and distant shading with the sun shadows disabled. It also checks that an unchanged clock freezes dust and that advancing the gust moves dust in each view. Inspect `build/Wild-Dunes.png` for any recurring bands or abrupt changes of detail.

Run the packaged game with `-- --verify` to exercise all three layouts. Add `--headless` before the first `--` to check embedded data without graphics. Confirm the process exits successfully and prints `SLIPCREST READY`. The probe does not load or change the player's preferences.

## Listen for repeats

After importing the project, run `tools/listen` with graphics, FFmpeg, Python 3 and NumPy. It captures the game mixer directly to `build/listen.wav` with fixed telemetry. The bike idles for six seconds, holds midrange until 12 seconds and holds 7,620 rpm until 22 seconds. It digs until 31 seconds, runs beside another identical bike until 40 seconds, then mutes. The step changes are intentional. Use `tools/capture` for ordinary acceleration, gear changes and landings.

The test checks for generator underruns, silent gaps, clipping, a working mute and separate stereo channels. It measures the normalized autocorrelation of the first difference of each channel at delays between 0.65 seconds and four seconds, with enough overlapping audio for comparison. A value near one indicates the same recording playing again. This check can catch repeated background detail even in a steady engine note. Listen as well to judge the timbre and transitions.

## Manual controller check

Select standard gamepad layouts in Steam Input. Pick Side by side and tune each vehicle separately. Have each player press A on their own controller. Hold RT on one only, then swap. Try RT + LT at rest and cross the other rider's tracks. Check the change in vibration as the tires load and unload. Confirm that Pause and Shake Off silence the motors. Change cameras independently, mark a new line, switch the split while paused and return to a marked start. Pause mid-fall, resume and press Y on just the fallen player's device. Reconnect a controller during a ride. Confirm the setups and seed survive Quit. Physical gamepad mappings, vibration, Remote Play latency and speaker playback require a hardware session.

## Freeride motion

Run `tools/godot --audio-driver Dummy --fixed-fps 30 --write-movie "$PWD/build/freeride.avi" -s tests/freeride_preview.gd --quit-after 610` and check the log for `Freeride preview completed`. Review the rear spray on brake release, rear-wheel pivot, rider separation and uphill framing. The last take starts at Wall Run. The same stick input begins two physics ticks after leaving the sand. The bike should finish one straight backflip and touch down without a crash. The preview uses the production scene with shake disabled, scripted controls and fresh terrain between takes. The two rigs can overlap momentarily on ejection. A physical pad session is still needed to judge trigger feel and rumble.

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

Run `tools/playground` for a 30 fps recording of the workshop, a head-to-head climb, a replay, a sunset freestyle run and a night drive. The shorter `build/Slipcrest-060.mp4` shows three normal-speed excerpts. Run `tools/godot --audio-driver Dummy --fixed-fps 30 -s tests/replay.gd` after that for 15 additional rendering checks including tire shadows, the recorded ghost, restored spray on repeated seeks, a saved photo and split view restoration. Check both logs for renderer errors even if the assertions pass.

For a motion comparison, run `tests/ride.gd` under Movie Maker at 30 fps on both builds. The same Launch Valley inputs load the rear tire, accelerate toward the lip, relax the suspension during flight, compress it on touchdown and hand the camera back to chase view. Compare the first nine seconds at matching timestamps. Faster machines reach each phase earlier. With the same inputs the first MX flight increased from 1.32 to 1.60 seconds. Both captures kept grip and peg errors below 0.000001 m.
