# Slipcrest

![Slipcrest dirt bike and quad](art/landscape.png)

Find a ridge, lay down a line, then try to beat your jump on the same sand. Ride solo or with a second local player. The MX 450 leans into turns and responds quickly in the air. The heavier ATV 700 takes a wider line and leaves two tracks. Both players can pick the same vehicle. Six drop zones share one 16.384 km square of desert. There are 268 km² to explore before the landscape repeats.

## Play

Download the [latest build](https://github.com/GriffinBoris/slipcrest/releases/latest) for your machine. No engine install, account or network connection is needed to play.

- **macOS** — Unzip and open `Slipcrest.app`. The universal build has a local ad hoc signature and has not been notarized by Apple. If macOS blocks the downloaded copy, the source works with Godot 4.7 as described below.
- **SteamOS / Linux x86-64** — Extract the archive. Run `./play.sh` for fullscreen or `./Slipcrest.x86_64` for a window. The game needs Vulkan. Add the executable as a non-Steam game with launch option `--fullscreen` and choose a standard Gamepad layout for each controller in Steam Input. The build runs natively on Linux. The `art` folder contains a portrait grid, landscape grid, hero, logo and mark.

In the garage use the D-pad or arrow keys to move up and down. Change a setting with left and right. Choose **Screen** to switch between Solo, Side by side and Top & bottom. Pick a vehicle for each rider and a drop zone. Confirm **Start ride** with A or Enter. A second rider can join with A on another gamepad or M for the arrow keys. You can mix gamepads and keyboard.

## First ride

Start in **Launch Valley** and hold the throttle straight through the first ridge. Pull back gently to raise the front wheel, then release the stick as you approach the landing. Turning the front wheel too far on touchdown can send you sideways. Brake before the crest to keep the jumps short.

For a bigger descent, select **Drop zone → High Divide**. Ride out along the crest and steer in the air to move your landing left or right. The triggers adjust your forward speed. Choose **Pause → Air steering → Ballistic** to keep pitch, yaw and roll without changing your flight path with the controls. **Assisted** is the default for both players.

To dig, stop on sand and hold **both triggers**. The front brake holds while the rear tyres spin. Watch the depth in centimetres, then release the brake and keep the throttle open to climb out. Follow the tracks back to see the cut and the banks of displaced sand. Try crossing the other player's ruts at an angle.

Use **Pause → Mark start** on the ground to remember each rider’s position and heading. **Restart line** returns both riders to those spots at rest. The previous tracks stay in the sand. Returning to the garage clears the marks. Swap the split direction during a ride with **Pause → Split**. The Performance graphics option reduces resolution and turns off the more expensive effects.

| Action | Gamepad | First keyboard layout | Second keyboard layout |
|---|---|---|---|
| Throttle / brake then reverse | RT / LT | W / S | ↑ / ↓ |
| Dig from rest | RT + LT | W + S | ↑ + ↓ |
| Steer on the ground or in the air | Left stick left / right | A / D | ← / → |
| Nose up / down | Left stick down / up | Q / E | I / K |
| Lean or roll in air | LB / RB | Z / X | J / L |
| Slide with rear brake | A | Shift | P |
| Chase, wide, helmet | X | C | N |
| Look back | B | V | B |
| Rotate camera | Right stick | — | — |
| Recover in place | Y | R | O |
| Toggle instruments | View | H | H |
| Pause | Menu | Esc | Esc |
| Confirm / join | A | Enter or Space | M |
| Back | B | Backspace or Esc | Backspace or Esc |
| Fullscreen | — | F11 | F11 |

A disconnected controller pauses the game. Use a free device to confirm the replacement. Turning off **Shake** also disables landing vibration. Some keyboards limit the number of simultaneously held keys.

The game saves preferences, combined distance, top speed and best airtime in Godot’s `user://riders.cfg`. Track deformation stays in memory during the session. The game keeps up to 2,048 modified 10 × 10 m patches and reclaims the oldest ones first. There are no races, missions, online servers or paid unlocks.

## Work on the game

Open `project.godot` in Godot 4.7 stable and run the main scene, or use the shell scripts below from a checkout. The GDScript project includes the prepared meshes, textures, audio and height data. Set `GODOT` to the full path of your editor binary if it is outside the usual search paths.

```sh
tools/check
tools/godot
```

Install matching Godot export templates to run `tools/package linux` or, on a Mac, `tools/package both`. Packages appear under `build/dist`. See the [simulation notes](docs/ENGINE.md), [validation and capture instructions](docs/TESTING.md) and [asset credits](docs/CREDITS.md).
