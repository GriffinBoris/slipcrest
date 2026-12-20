# Validation

Run `tools/check` on a clean checkout. It imports resources, runs the headless simulation suite and verifies three input sequences that can also run from an exported game. A failed assertion or unexpected engine error fails the script.

Run `tools/capture` with a working graphics device and FFmpeg. It creates snapshots of the garage, pause, help, join, solo and two split layouts. It also renders a scripted ride in Movie Maker mode at 30 frames per second with four 120 Hz simulation steps per frame. It writes a preview with audio, a silent half-speed copy, a short GIF, and a contact sheet in `build/`. The captured game receives scripted throttle, steering, lean, pitch, camera and menu inputs. Camera, steering, suspension, dust and sand use the same code as interactive play. Movie Maker timing does not measure interactive performance.

## Reference checks for v0.2.0

- The 120 checks in `tests/check.gd` include shared rut depth across positive and negative tile seams, pressure and slip effects, no cutting during flight, ejected sand under load, gravity, steering, air control, gear-independent braking, reverse, crash recovery and four consecutive jumps on both machines. Idle checks cover all six drop zones.
- On the Launch Valley start grid, hold both triggers for eight seconds, then settle the disturbed cells for seven seconds. In the reference check the deepest settled cuts were 40.4 cm on the MX and 46.3 cm on the ATV. The highest banks were 19.2 and 22.4 cm. The test checks that the settled volume error is below 0.00001 m³ before tile eviction and that each vehicle drives out under throttle.
- With both machines airborne 30 m above the start, one second of the same steering input must deflect the Assisted line by over 1.4 m and the Ballistic line by under 15 cm. Neither mode can generate lift or write tracks in air.
- The contact tests compare rendered axle positions with suspension travel and check the solved wrist and ankle targets. These checks catch transform errors. Inspect the mesh visually for possible clipping at extreme steering angles.
- Check the timing on `build/reel.png` and `build/Slipcrest-half.mp4`. The first 8 seconds show an MX descending High Divide with a small rightward input in flight. From 8 to 14 seconds the ATV spins its rear wheels, then the driver releases both controls for one second before applying throttle to drive out. The chase camera comes back behind the rider. In the 30 fps reference capture the dig reached 43.5 cm at the rear tyre. Both scripted runs finished upright.
- From 18.9 seconds onward, the second rehearsal shows the garage, a side view of the bike takeoff, and both split layouts. Check wheel gaps, suspension rebound, returning spray and the old ruts seen by both cameras. The capture checks camera clearance, grip and peg positions. Fast steering, unusual terrain and contact between riders can still cause clipping.
- Render and input tests cover guidance labels, joining with an independent device, reconnecting two lost controllers, changing the split while paused, mark and restart, and reloading settings. The tests use synthetic device events. Physical controller mappings, vibration, Steam Remote Play latency and speaker output require a hardware session.
- Run the packaged game with `-- --verify` for a scripted launch in all three layouts. Add `--headless` before the first `--` to test the embedded data without graphics. Check the exit status and the final `SLIPCREST READY` line. Verification ignores player settings.

## Manual controller check

Select a standard gamepad layout in Steam Input for each device. Choose Side by side in the garage. Have each player confirm with their own A button. Hold RT on one device only, then swap. Confirm that each camera can switch independently. Cross the other rider’s tracks, use the rear brake to slide, and try a second pass from a marked start. Pause and switch to Top & bottom without restarting. Disconnect a pad, check that the game pauses, and use A on the returning device. Confirm the game saves the selected layout after Quit.

After the jump, stop both machines on a level patch. Use RT + LT to dig with one vehicle, then let the second vehicle cross the banks. Pause with loose sand in motion. Resume and check for a continuous collapse, then switch Air steering to Ballistic and compare another jump from the same mark.
