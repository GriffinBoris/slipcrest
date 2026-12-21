# Slipcrest

![Slipcrest dirt bike and quad](art/landscape.png)

Find a ridge, lay down a line, then cross the same ruts with another rider. Seven drop zones share a desert of about 104 square miles before the landscape repeats. Choose Solo, Side by side or Top & bottom. Each player can tune a different machine or race on the same model.

| Vehicle | Ride |
|---|---|
| MX 450 | A nimble dirt bike. Shift your weight to balance on either wheel. |
| ATV 700 | A broad, steady utility quad with a strong low end. |
| Sand Rail 1600 | A long-wheelbase buggy with a full cage, live dashboard and a belted driver. |
| Dune Twin 350 | A light, high-revving sport quad. Try paddle tires on a steep climb. |

## Play

Download the [latest build](https://github.com/GriffinBoris/slipcrest/releases/latest) for your machine. No engine install, account or network connection is needed to play.

- **macOS** — Unzip and open `Slipcrest.app`. The universal build has a local ad hoc signature and has not been notarized by Apple. If macOS blocks the downloaded copy, the source works with Godot 4.7 as described below.
- **SteamOS / Linux x86-64** — Extract the archive. Run `./play.sh` for fullscreen or `./Slipcrest.x86_64` for a window. The game needs Vulkan. Add the executable as a non-Steam game with launch option `--fullscreen` and choose a standard Gamepad layout for each controller in Steam Input. The build runs natively on Linux. The `art` folder contains a portrait grid, landscape grid, hero, logo and mark.

In the garage use the D-pad or arrow keys to move up and down. Change a setting with left and right. Choose **Screen** to switch between Solo, Side by side and Top & bottom. Pick a vehicle for each rider and a drop zone. Confirm **Start ride** with A or Enter. A second rider can join with A on another gamepad or M for the arrow keys. You can mix gamepads and keyboard.

## Pick a line and tune your ride

The first launch rolls a random **Dune seed**. Highlight **Drop zone** to scout the view, then use left and right to choose a start. **Wild Dunes** finds a different downhill line for each seed. The six training and sightseeing locations keep familiar approaches. To get a new desert, highlight **Dune seed** and press A or Enter. Left and right step through adjacent seeds. A change clears the old tracks and selects Wild Dunes. The game remembers the seed. Try 074105 for the descent in the preview.

Watch for wind lifting loose sand off the ridges. Both players see the same gusts. The wind carries tire spray and tugs at airborne sand. Park on a crest to hear the wind between gusts.

The engine follows throttle, load and gear changes. Both riders have their own engine, exhaust and tire sounds, even on matching vehicles. Use **Pause → Audio** to mute the game.

Choose **Workshop** in the garage. In split-screen select the rider first. Change the vehicle, tires, motor, power map and suspension with left and right. The vehicle preview, engine power and bump travel reflect your selections. Choose **Done** or press B to save. **Restore stock** resets only the selected model for that rider.

- **Tires** — All terrain for mixed ground, Paddle for loose sand or Hardpack for lower rolling resistance.
- **Motor** — Stock, Torque for shorter gearing or High rev for more peak power.
- **Power** — Standard, Mellow for smoother acceleration or Race for maximum output.
- **Suspension** — Standard, Plush for longer travel or Firm for less movement under braking and acceleration.

## First ride

Start in **Launch Valley** and hold the throttle straight through the first ridge. Pull back gently to raise the front wheel, then release the stick as you approach the landing. Turning the front wheel too far on touchdown can send you sideways. Brake before the crest to keep the jumps short.

For a bigger descent, select **Drop zone → High Divide**. Ride out along the crest and steer in the air to move your landing left or right. The triggers adjust your forward speed. Choose **Pause → Air steering → Ballistic** to keep pitch, yaw and roll without changing your flight path with the controls. **Assisted** is the default for both players.

Try **Mark start** on a soft stretch of sand. Accelerate, come back to your mark and ride your own line. A tire sinks deeper on the first pass. The floor of the rut packs down, so you can carry more speed on the next pass. Both riders can feel that change.

In a turn, tap **A** to break the rear tire loose. Straighten up as you ease off the brake. A tire sliding broadside plows a ridge of sand ahead of its sidewall. Catching that bank can throw the rider. In the air, tap **LB** or **RB** for a small roll correction and release early to level out.

To dig, stop on sand and hold **both triggers**. The front brake holds while the rear tires spin. Watch the depth in inches, then release the brake and keep the throttle open to climb out. Follow the tracks back to see the cut and the banks of displaced sand. Try crossing the other player's ruts at an angle.

For a **wheelie**, roll forward, hold the throttle and pull the left stick back. Ease the stick toward center to put the front tire down. For a **stoppie**, build speed, release the throttle, brake and push the stick forward. Use the bike or either quad. A hard impact can throw the rider clear and send the chassis tumbling independently. The rail driver stays inside the cage. Wait about four seconds to respawn or press Y to recover now.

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

A disconnected controller pauses the game. Use a free device to confirm the replacement. Turning off **Shake** also disables controller pulses over uneven sand and on landing. Some keyboards limit the number of simultaneously held keys.

The game saves the seed, workshop setups, preferences, combined distance, top speed and best airtime in Godot’s `user://riders.cfg`. Track deformation stays in memory during the session. The game keeps up to 3,072 modified patches about 16 feet across and reclaims the oldest ones first. There are no races, missions, online servers or paid unlocks.

## Work on the game

Open `project.godot` in Godot 4.7 stable and run the main scene, or use the shell scripts below from a checkout. The GDScript project includes the prepared meshes, textures, audio and height data. Set `GODOT` to the full path of your editor binary if it is outside the usual search paths.

```sh
tools/check
tools/godot
```

Install matching Godot export templates to run `tools/package linux` or, on a Mac, `tools/package both`. Packages appear under `build/dist`. The [SteamOS install notes](docs/STEAMOS.md) cover registration and artwork. See the [simulation notes](docs/ENGINE.md), [validation and capture instructions](docs/TESTING.md) and [asset credits](docs/CREDITS.md).
