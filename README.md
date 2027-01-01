# Slipcrest

![Slipcrest Turbo UTV cresting a dune](art/landscape.png)

Ride solo, split the screen, or share an island with up to nine friends. Pick one of 17 starts on the same map. The high dunes fill the east, down to five kilometres of hard wet beach. Follow the river through the woods, cross the mud at low tide, climb the volcano or thread the sandstone canyons in the south.

| Vehicle | Ride |
|---|---|
| MX 450 | A nimble dirt bike. Shift your weight to balance on either wheel. |
| ATV 700 | A broad, steady utility quad with a strong low end. |
| Sand Rail 1600 | A long-wheelbase buggy with a full cage, live dashboard and a belted driver. |
| Dune Twin 350 | A light, high-revving sport quad. Try paddle tires on a steep climb. |
| Turbo UTV | A side-by-side with a boost gauge. Stay on the throttle between gates to keep the turbo spooled. |
| Trophy Truck | A heavy desert truck with a long-travel suspension and a V8 exhaust note. |

## New in 0.41.0

- Every machine has the new driving, alone and in split screen. The quads, the sand rail, the UTV and the truck steer, slide, spin donuts and lean by the same rules as the dirt bike, each with its own weight. Leaning in the air now tilts a machine as well, so you can stand it up before you land. Switch it on under **Settings → Driving**. Online rides stay on Classic for now.
- The dune field is larger. Middle and small dunes fill the flats between the great ones, a new line of dunes runs behind the beach, and the beach with its wreck lies farther out.
- Two new places. A stone quarry has a haul road, high benches and a flooded pit to jump into. At Fern River Falls the river drops 75 feet into a pool, and a cave behind a thin veil of water leads up into the volcano.
- Spray follows your speed. It starts at the tire, stays low when you pull away, and grows high, long and wide as you get faster, on every ground and in water.
- The view holds together. Mesas and cliffs keep their outline from far away, grass and stones reach farther out, lakes and rivers mirror their banks, and the flickering white spots are fixed. When a scene gets heavy, the game now lowers the resolution first and takes detail away last.
- The great geyser throws torn water that falls back around the vent, and its steam drifts off with the wind.
- Calloway Climb, Crest Line and both Beach Runs are longer, so there are new best times to set.
- Everyone needs 0.41.0 to ride together.

## Play

Download the [latest build](https://github.com/GriffinBoris/slipcrest/releases/latest) for your machine. Local rides work offline and need no Godot install.

- **Windows x64** — [Download the portable ZIP](https://github.com/GriffinBoris/slipcrest/releases/latest/download/Slipcrest-Windows-x86_64.zip), extract all files and open Slipcrest.exe. See [Windows setup](docs/WINDOWS.md).
- **macOS** — Unzip and open `Slipcrest.app`. The universal build has a local ad hoc signature and has not been notarized by Apple. If macOS blocks the downloaded copy, the source works with Godot 4.7 as described below.
- **SteamOS** — Use the [quick install](#steamos-quick-install) below. For other Linux x86-64 desktops, extract the archive and run `./play.sh`. The game requires Vulkan.

## First ride

Open **Single Player**. From **Free ride**, press **↑** for **Drop zone** and confirm to open the map. Move between starts with the arrow keys or D-pad, confirm one, then confirm **Free ride**. At Long Beach, run along the wet sand, then climb into the dunes. Roll over a crest, turn back and cross your tracks. Rolling tires pack the floor. Spinning tires deepen the rut and push sand onto its shoulders.

- **Workshop** changes the vehicle and build. In **Ride setup** choose weather and sandworms. Open **Preferences** to adjust controls, sound and graphics.
- **Start / Esc → Map** shows places, tracks and race gates. **M** toggles the map in a single view with default keys. Pin a place with **A / Enter** or travel with **X / C** when available. See the [field guide](docs/PLAYGROUND.md) for routes.
- **Pause → Mark start** remembers each rider’s position and heading. **Restart line** returns you there with the ruts intact. **Drop zone → Marked line** requires the same number of riders.
- **Multiplayer → Split screen** shares the sand between two local riders. Have the second rider press **A** on another controller or **M** for the second keyboard layout.
- **Multiplayer → Online free ride** lets you host, browse public rides or join by four-digit code. Use matching builds. [Ride together](docs/FRIENDS.md) covers rooms, LAN and camps.

## Rides and events

Race **Dune sprint** or compare a standing half mile on the old airstrip at **Kite Field**. In **Build a course**, place gates with D-pad right or **F** and save from the pause menu. Choose **Custom race** to run your course. In **Freestyle**, link slides, wheelies and airborne tricks. In the air the controls only shift your weight and tilt the vehicle. Hold the rear brake together with a direction to throw it into a flip, spin or whip. Release the controls before landing to let Assisted air steering help level the vehicle.

**Pause → Settings → Driving** switches every machine between the classic and the new driving physics, also in the middle of a slide. In the new one the stick is the angle of the front wheels at any speed, the drift button is the rear brake, and leaning and steering turn a machine in the air without a button. Leaning back or forward flips the bike and the quads. The heavy machines only tip their nose. Steering tilts a machine and swings its nose round, so steer away from the side it hangs to and it comes upright. Let go and the turn fades. Online rides stay on Classic.

In an online free ride, open **Pause → Challenge** for races, tag, infection, convoys and stunt jams. [Room challenges](docs/FRIENDS.md#room-challenges) lists them all.

## Controls

These are the defaults. Each keyboard layout has its own bindings. Gamepads share one button layout. Sticks and triggers keep their analog functions. Menu navigation, workshop inspection and replay use fixed controls. During a solo or online ride, use either keyboard layout or a gamepad to take control. In split screen each rider keeps the device they joined with.

| Action | Gamepad | First keyboard layout | Second keyboard layout |
|---|---|---|---|
| Throttle / brake then reverse | RT / LT | W / S | ↑ / ↓ |
| Standing burnout / pivot | RT + LT | W + S | ↑ + ↓ |
| Donut, less brake for a wider circle | RT + LT + left stick | W + S + A / D | ↑ + ↓ + ← / → |
| Steer on the ground, tilt and turn a little in the air | Left stick left / right | A / D | ← / → |
| Weight back / forward, nose up / down in the air | Left stick down / up | Q / E | I / K |
| Lean, or tilt sideways in the air | LB / RB | Z / X | J / L |
| Rear brake; in the air, hold with a direction to throw a flip, spin or whip | A | Shift | P |
| Power slide while steering | Full RT | W | ↑ |
| Rear brake drift while steering | RT + A | W + Shift | ↑ + P |
| Chase, wide, helmet | X | C | N |
| Look back | B | V | B |
| Look left / right / up / down | Right stick | 3 / 4 / 5 / 6 | Keypad 4 / 6 / 8 / 2 |
| Hook up or release the tow strap | Click left stick | T | U |
| Recover in place | Y | R | O |
| Manual shift down / up | D-pad down / up | 1 / 2 | [ / ] |
| Manual clutch | Hold right stick button | G | Period |
| Place / undo gate as rider one | D-pad right / left | F / Backspace | Backslash / Delete |
| Toggle instruments | View | H | Keypad 0 |
| Pause | Menu | Esc | Esc |
| Confirm / join | A | Enter or Space | M |
| Back | B | Backspace or Esc | Backspace or Esc |
| Fullscreen | — | F11 | F11 |

A disconnected controller pauses the game. Use a free device to confirm the replacement. Use **Pause → Settings → Vibration → Off** to disable all controller pulses. Some keyboards limit the number of simultaneously held keys.

## Tow rescue

Choose **Tow rescue** in the garage, then join with a second controller. Use left and right to choose a 30 ft practice pull at Kite Field with a Sand Rail, a 90 ft pull at Heron Flats with a Turbo UTV, or a 180 ft haul at Painted Slots with a Trophy Truck. Player two starts buried in a utility quad. Each challenge supplies stock machines and fresh ground, leaving free-ride setups and tracks alone.

1. Either player clicks the **left stick** (T or U on the keyboard) to attach the strap. This starts the timer.
2. The lead driver takes up slack and accelerates. The quad releases the brakes and can add throttle. Watch the tension bar and ease off if it turns orange.
3. Tow the quad through the checkered flags while still connected. The game saves your best time per course and your total number of rescues.
4. Press **Y** to retry or **Pause → Swap roles** to start fresh with the other driver. Choose **Garage** to return to your ride.

In normal two-player free ride, drive within 30 ft and slow both vehicles below 3 mph. Click the left stick to hook up or release any pair of machines. A crash, recovery or excessive strain can disconnect the strap. If you get stuck alone, rock back and forth to climb out or press **Y** to recover. After a crash you stay down until you press the same button.

## Replay and photos

Choose **Pause → Replay / Photo** to review the last 12 seconds. Press A or Space to pause playback. Scrub with the left stick or arrow keys, orbit with the right stick or WASD and zoom with the triggers or Q and E. Click the left stick or press T for normal or half speed. Switch riders with X or C. Hide controls with View or H. Press Y or R to save a clean PNG, then B or Esc to return to the paused ride.

Photos live in Godot’s `user://photos` directory. The usual location on SteamOS is `~/.local/share/godot/app_userdata/Slipcrest/photos`. On macOS look under `~/Library/Application Support/Godot/app_userdata/Slipcrest/photos`. Replay shows the recorded riders, vehicles and spray over the sand as it looked when paused. Track depth stays fixed during playback. Towing hardware is hidden.

## Saves

Godot stores the rider profile in `user://riders.cfg`, bindings in `user://controls.cfg` and local tracks in `user://riders-island/000000.sct`. Keep `riders-island-camp.cfg` and `riders-island-camp-island/` together when [backing up a camp](docs/STEAMOS.md#where-the-files-go). The archive includes terrain edits, the ride clock and marked starts. Returning players resume the archive selected by their old profile. Subsequent saves use the shared slot. Rescue practice and multiplayer use separate ground.

## SteamOS quick install

Exit Slipcrest and keep Steam signed in. In Desktop Mode, run this in Konsole.

```bash
curl -fL --retry 3 https://github.com/GriffinBoris/slipcrest/releases/latest/download/install-steamos.sh -o "$HOME/install-slipcrest.sh" &&
bash "$HOME/install-slipcrest.sh"
```

See [SteamOS installation](docs/STEAMOS.md) if several people use the machine or you already have a manual shortcut.

## Work on the game

Use **Godot 4.7 stable .NET**, **.NET SDK 10** and Python 3. Set `GODOT` to the editor executable if necessary. The checkout includes the prepared assets.

```sh
tools/check
tools/godot
```

[Architecture](docs/ARCHITECTURE.md) maps the code. [Engine](docs/ENGINE.md) describes the simulation and asset bakes. [Testing](docs/TESTING.md) covers focused checks, benchmarks and exports. See [credits and licenses](docs/CREDITS.md) for third-party content.

## Build and release

Install matching .NET export templates. Run `tools/package linux`, `tools/package windows` or `tools/package mac`. Use `tools/package all` on macOS for all three targets. Packages in `build/dist` include the runtime.

Before tagging, set both version fields in `export_presets.cfg` and `config/version` in `project.godot`. Write one to three release highlights of up to 72 characters each in `tools/steam/notes.txt`. The package step generates `update.json` for Gaming Mode. A matching `vX.Y.Z` tag runs tests and packaging concurrently. Publishing requires the full suite and all three platform checks. Only the publication job can write releases.
