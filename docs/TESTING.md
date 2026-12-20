# Validation

Run `tools/check` on a clean checkout. It imports resources, runs the headless simulation suite and verifies three input sequences that can also run from an exported game. A failed assertion or unexpected engine error fails the script.

Run `tools/capture` with a working graphics device and FFmpeg. It creates snapshots of the garage, pause, help, join, solo and two split layouts. It also renders a scripted ride in Movie Maker mode at 30 frames per second with four 120 Hz simulation steps per frame. It writes a preview with audio, a silent half-speed copy, a short GIF, and a contact sheet in `build/`. The captured game receives scripted throttle, steering, lean, pitch, camera and menu inputs. Camera, steering, suspension, dust and sand use the same code as interactive play. Movie Maker timing does not measure interactive performance.

## Reference checks for v0.1.0

- The 86 checks in `tests/check.gd` include shared rut depth across positive and negative tile seams, pressure and slip effects, no cutting during flight, ejected sand under load, gravity, steering, air control, gear-independent braking, reverse, crash recovery and three consecutive jumps on both machines.
- The contact tests compare rendered axle positions with suspension travel and check the solved wrist and ankle targets. These checks catch transform errors. Inspect the mesh visually for possible clipping at extreme steering angles.
- The contact sheet at `build/reel.png` shows a side view of the first takeoff around 4–6 s. Check the front and rear wheel gaps, rebound, the return of spray after landing and the old rut seen by both cameras after the next start. Review `build/Slipcrest-half.mp4` for fast motion.
- Render and input tests cover guidance labels, joining with an independent device, reconnecting two lost controllers, changing the split while paused, mark and restart, and reloading settings. The tests use synthetic device events. Physical controller mappings, vibration, Steam Remote Play latency and speaker output require a hardware session.
- Run the packaged game with `-- --verify` for a scripted launch in all three layouts. Add `--headless` before the first `--` to test the embedded data without graphics. Check the exit status and the final `SLIPCREST READY` line. Verification ignores player settings.

## Manual controller check

Select a standard gamepad layout in Steam Input for each device. Choose Side by side in the garage. Have each player confirm with their own A button. Hold RT on one device only, then swap. Confirm that each camera can switch independently. Cross the other rider’s tracks, use the rear brake to slide, and try a second pass from a marked start. Pause and switch to Top & bottom without restarting. Disconnect a pad, check that the game pauses, and use A on the returning device. Confirm the game saves the selected layout after Quit.
