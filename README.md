# Slipcrest

Choose **Single Player** to ride solo or **Multiplayer** for online and split-screen rides. **Workshop** is on the main menu, with quick access from solo and split-screen setup.

![Slipcrest Turbo UTV cresting High Divide](art/landscape.png)

Ride solo, split the screen, or share a desert with up to nine friends. Pick one of seventeen drop zones, tune your vehicle and carve a line through the sand.

| Vehicle | Ride |
|---|---|
| MX 450 | A nimble dirt bike. Shift your weight to balance on either wheel. |
| ATV 700 | A broad, steady utility quad with a strong low end. |
| Sand Rail 1600 | A long-wheelbase buggy with a full cage, live dashboard and a belted driver. |
| Dune Twin 350 | A light, high-revving sport quad. Try paddle tires on a steep climb. |
| Turbo UTV | A side-by-side with a boost gauge. Stay on the throttle between gates to keep the turbo spooled. |
| Trophy Truck | A heavy desert truck with a long-travel suspension and a V8 exhaust note. |

## New in 0.34.0

- The whole desert and coast look new. Ride through the sandstone arch, stop at a tent camp and look up at the light coming through the canvas. Rocks and cliffs now sit in banks of sand and broken stone.
- Try Alder Flats after a pass through the mud. The forest floor has hummocks, roots and puddles you can feel, and wet soil clods fly off the tires. Water sheets out to both sides when you hit a puddle fast.
- In **Single Player** and **Split screen**, go up from **Free ride** to choose a drop. Preview the terrain, confirm the place, then confirm Free ride to start.
- Open the ride menu with **Start / Esc**. **Map** is directly below Resume and **Return to garage** is one press up. Use **M** to toggle the map when riding in a single view with the default keys. The game shows the current region after you travel. In a race the same map shows the course and gates.
- Host at the coast directly from **Multiplayer → Online free ride → Drop zone**. From **Create ride** press **RB / E** once to switch from Launch Valley to Kestrel Beach. In an existing online free ride use **Pause → Map → Places** and press **X / C** on a named destination to travel. The three coastal stops are at the top.
- Ride the same stretch of Sundial Canyon a few times. Graded trails now cut more deeply over filled washes than over shallow sandstone. Loose material piles up along the ruts.

## New in 0.33.2

Highlight **Single Player → Free ride** and press **RB / E** to open Ride setup. Go down three rows to **Drop zone**. From Launch Valley, move **Drop zone** right once for **Kestrel Beach**, twice for **Alder Flats** or three times for **Whaleback Dunes**. You can start at all three in split screen too.

- Take the Sand Rail west along the beach. Stay just above the foam where the cliffs pinch in, or dip a wheel in the surf. Look back from **Pause → Replay / Photo** to see your wakes.
- Aim the UTV straight across the creek at Alder Flats. Turn around and try the crossing in your first set of ruts. Watch for trunks when you leave the open gap.
- Ride north from Whaleback for the ocean. For a change of surface, start at Launch Valley and follow the orange posts into Sundial Canyon. Use **Pause → Map → Trails** to find 13 timed routes, each rideable in either direction.

**Online free ride** supports up to ten riders. Update everyone to the same build. Everyone starts at the drop chosen above **Create ride**. Use **Pause → Teleport to rider** to catch up with a friend. Heron Wash and Heron Fork remain local. See [Ride together](docs/FRIENDS.md) for room, camp and LAN instructions.

## New in 0.32.1

Choose **Single Player → Heron Fork** or **Multiplayer → Split screen → Heron Fork** for a short race with two ways across. Pass between blue wave flags for the ford or orange ridge flags for the bank. Cross the next two gates of that color and aim for the checkered flags. Each rider can choose a different route. Compare your split at the exit, then retry against your best ghost.

Choose **Single Player → Ride setup → Free ride** and set **Drop zone** to **Heron Wash**. Try the two flooded channels, launch off the bar, or stay dry around the outside. Split screen uses the same setup. Each wheel leaves a wake. Watch the ripples spread away from a turn in **Replay / Photo**, then cross the same channel again to feel your ruts.

**Heron Wash and Heron Fork are local in this release.** If you host a network ride with the wash selected, everyone starts in Launch Valley. Leaving restores the wash selection and your local tracks. Update every rider to the same current version before starting a shared ride.

The new C# runtime shares more work across the two views. Both players keep full tire contact, suspension and terrain simulation. See the [playground tests and roadmap](docs/PLAYGROUND.md) for measured results and current limits.

## New in 0.31.1

- In **Workshop → Performance lab**, try **Compression** and **Rebound** to see one corner of the chassis take a bump. Use **Front PSI** and **Rear PSI** to change the contact patch, then compare power and torque with the gray stock curves. Each build slot remembers its own settings.
- Try a pass across soft sand, then drive along your own tracks. Rolling tires pack the line. Spinning tires tear it open. Loose shoulders can collapse, and wind picks up dry sand from exposed edges.
- The first garage visit measures frame time on the current GPU, driver and display size. Adaptive targets limit the garage to 85% 3D scale. The HUD stays at display resolution. Pick **Native** for full resolution or adjust shadows, terrain, vegetation, particles and anti-aliasing separately in **Preferences → Detail**.
- In the helmet camera, look toward the exit of a slide and use the digital tachometer to time your next shift. Enable **Telemetry** to check frame time, slow frames and the number of waiting sand packets.
- Online groups need matching builds. Nearby tracks get priority and small corrections blend into settled ground. See [Ride together](docs/FRIENDS.md).

## New in 0.30.0

- **Cut deeper ruts.** Roll, accelerate, reverse or slide to move sand. Follow your own tracks to dig deeper and watch **RUT** for the depth beneath your rear tires. Holding both triggers still lets you do a standing burnout.
- **Find a ride faster.** Choose a mode from the new grid. Race objectives, online room details and airtime each have space on the HUD.
- **Ride smoother.** The garage and HUD take less work to draw. Heavy drifts spread sand settling across frames, and distant dunes no longer reuse unrelated tracks. For slower devices, try **Settings → Preferences → Frame target → Performance**.
- **Update the whole group.** All riders need the same version to share the new terrain physics. Private camps now preserve deeper ruts and taller banks when friends rejoin.

## Play

Download the [latest build](https://github.com/GriffinBoris/slipcrest/releases/latest) for your machine. Local rides work offline and need no Godot install.

- **Windows x64** — [Download the portable ZIP](https://github.com/GriffinBoris/slipcrest/releases/latest/download/Slipcrest-Windows-x86_64.zip), extract all files and open Slipcrest.exe. See [Windows setup](docs/WINDOWS.md).
- **macOS** — Unzip and open `Slipcrest.app`. The universal build has a local ad hoc signature and has not been notarized by Apple. If macOS blocks the downloaded copy, the source works with Godot 4.7 as described below.
- **SteamOS** — Use the [quick install](#steamos-quick-install) below. For other Linux x86-64 desktops, extract the archive and run `./play.sh`. The game requires Vulkan.

Use the D-pad or arrow keys to move, left and right to adjust a choice, **A / Enter** to select and **B / Esc** to go back.

- **Single Player** opens the mode grid. Press **A / Enter** on **Free ride** to explore or choose an event. Press **RB / E** on a dune event to open **Ride setup** with that event selected. Choose your vehicle, drop zone, weather, seed and sandworms there. The bottom row includes **Workshop**.
- **Multiplayer → Online free ride** lets you create a room, browse public rides or enter a four-digit code.
- **Multiplayer → Split screen** opens the shared modes. In **Ride setup**, choose the layout and both vehicles. When the ride starts, have the second player press **A** on another controller or **M** for the arrow keys.
- **Settings → Preferences → Frame target** shows the current FPS, display resolution, 3D scale and GPU. Native locks full resolution. Adaptive targets normally scale down to 85% in solo and 80% in split-screen. On slower machines adaptive mode can lower shadow and sand detail and scale the 3D scene to 50–70%. The menus and HUD stay sharp.
- Choose **Performance** under **Frame target** to keep that lighter setting. The separate **Settings → Graphics** option controls lighting effects.
- For delivery, motocross, parks and private competitions see the [events guide](COPPER-RUN.md).

During a ride, the current objective sits near the top. The online room and rider count have their own space on the right. Airtime, drift and landing messages appear lower down in each rider’s view.

## SteamOS quick install

**SteamOS updater fix in 0.27.1** — If an older version shows **Update interrupted** after testing the download, exit Slipcrest and run the installer below once. It keeps your saves and controls and removes the old managed build after verification. [Reinstall instructions](docs/STEAMOS.md#reinstall-slipcrest)

**Required updates from 0.24.0** — Slipcrest checks for a stable release at startup. On SteamOS, press **A** to download a required update and **A** on **Restart & Play** after verification. **B** exits to Steam during a required update. An active ride can finish. If GitHub is unreachable, local play is available when no newer version is known. Internet play needs a successful check. Standalone Mac and Linux builds link to the release for manual installation.

**Moving from 0.19.0–0.23.0** — Both riders should update once from Gaming Mode. From **Start ride**, press **↑ ↑ A** to open **Updates**, then **A** to download and **A** on **Restart & Play**.

**First install or upgrading from 0.18.2 or earlier** — Keep Steam signed in and exit Slipcrest. Run these lines once per machine in Desktop Mode’s Konsole or an existing SSH session. This installs the launcher, shortcut and artwork.

```bash
curl -fL --retry 3 https://github.com/GriffinBoris/slipcrest/releases/latest/download/install-steamos.sh -o "$HOME/install-slipcrest.sh" &&
bash "$HOME/install-slipcrest.sh"
```

See [SteamOS installation](docs/STEAMOS.md) if several people use the machine or you already have a manual shortcut.

## Rides and events

- **Single Player → Delivery route** starts at Copper Wells. Select **Red Basin MX** or **Parks & games** from Single Player to go directly to those activities.
- **Multiplayer → Online races & tag** opens private events for up to ten riders. Everyone needs the same version and mode. In the development build, choose **Pause → Leave ride** for the garage or **Online → Return to solo** to stay in Copper Run.
- The delivery and racing area keeps its own builds and MX times. Open **Menu → Workshop** there or use **T** on a keyboard. Free ride and split-screen share the main Workshop.
- Open **Pause → Map** in free ride. Use Up and Down to select a place, Left and Right to zoom, A or Enter to pin it and X or C to travel to a named drop. Split-screen riders travel together. Try the six jumps at Six Pack, service a worn vehicle at the center of Copper Wells or drive through the ore towers at Iron Cut.
- **Recovery call** sends a solo rider to a buried quad. Stop within 30 ft and use the tow binding. Ease forward and pull the quad 60 ft to earn 125 CR. The optional **Winch** reels in slack under low tension. The map saves your best recovery time.
- Find six parts marked by yellow crates with blue flags. Each pays 60 CR. Land the daily airtime target for 75 CR once per UTC day. Drive five free-ride miles with a vehicle to unlock Midnight for it, or recover all six parts to unlock it across the garage. Choose liveries in **Workshop → Performance lab**. All vehicles remain available.
- With **Wear & heat** on, impacts can bend suspension and sliding wears tires independently. An overheated motor cuts out briefly. Ease off to cool it or stop and service the vehicle. A manual clutch release under throttle helps break traction.
- Use the shoulder buttons or Q and E for tabs. **Preferences** includes input curves, air response, countersteer, master volume, HUD styles, callsigns and a cockpit mirror for the UTV, rail and truck on a single screen. Adaptive graphics targets 60, 45 or 30 FPS. Native keeps a fixed scale. Enable telemetry to see frame time, local physics time, scale and queued contact packets.
- A four-digit room now supports [ten challenges, spectating and shared pins](docs/FRIENDS.md#riding-together-in-open-desert). Use the same build on all clients so everyone sees the same tire tracks. The existing relay works with this release.

## Living Sands in 0.27.0

**Race a friend up any dune.** In a four-digit room, stop at the base, open **Pause → Challenge**, choose **Hill climb** and confirm. Ride at least 100 ft and press **D-pad right** or **F** at the summit. Your friend chooses **Pause → Join challenge**. When everyone is ready, select **Start challenge**. Rematch on the churned-up hill or keep riding. [Room challenges and shared saves](docs/FRIENDS.md#room-challenges)

- Set **Weather → Day cycle** for a seeded dust front in the first two minutes after the start of a fresh desert clock. Watch the wind lift sand and the headlights come on. Fixed Day stays clear. Turning off Shake also disables heat shimmer and acceleration camera motion while riding.
- Slide under throttle into loose sand. An unsupported edge can fail after the tire has left. Loose fill yields under load and the sidewalls catch deep ruts at low speed. Heavy clumps in the spray follow moving sand parcels.
- In **Workshop → Build slot**, pick A, B or C for each vehicle and rider. Slots remember parts, paint and advanced tuning. **Performance lab** has turbo and supercharger kits, short or tall gearing, rear differential coupling on four-wheelers, independent bump and rebound, paddle size and team graphics. Fit Paddle tires to change paddle size. The dyno estimates steady-state engine output before clutch and tire losses. Each metric shares one scale across both stock and tuned curves. The peak labels include RPM.
- Enable **Wear & heat** in the lab for clutch fade, heat cutouts, failed dampers and engine damage. Lift to cool a hot clutch. For a failed damper or limp mode, stop below 3 mph and use **Pause → Service vehicle**. Wear lasts for the current vehicle instance. The original Private pair and LAN modes use base workshop settings.
- Ride within roughly 110 ft of named sites in free ride. Check **Workshop → Rider log** for discoveries, miles, speed, airtime, drift duration and room finishes. Three discoveries unlock Glacier graphics and ten unlock Ember. Pick a design in **Performance lab → Livery**.
- The creator of an unlisted four-digit room can use **Pause → Save camp** and **Multiplayer → Online free ride → Reopen camp** to return with a fresh invite code. Saved terrain stays on the creator's machine. Friends receive a reduced-detail surface near them as they ride.

## Engine audio in 0.26.0

Each vehicle has its own engine sounds from idle through full throttle. Listen for the MX 450’s sharp revs, the utility quad’s lower beat, the Sand Rail’s boxer growl and the Dune Twin’s high rasp. In the Turbo UTV, compare the short hiss after a tap with the longer release after a climb. The Trophy Truck alternates two V8 throttle hits. The [recorded and generated sounds](docs/CREDITS.md) ship with the game and work offline.

## Living desert in 0.23.0

Choose **Free ride → Launch Valley**. When you see the windmill, bear right toward the sandstone arch. Watch the oryx raise their heads, listen for a flock taking off and drive between the pillars. A place name appears beneath the drop zone as you approach. Try **Pause → Replay / Photo** to follow the birds from another angle.

- Explore all seventeen drop zones and the open desert. Look for acacia stands and palm groves down low, rock spires on broken ground and tent camps on flatter sand. Dust devils, tumbleweeds and drifting balloons give you moving reference points.
- **Ride setup → Dune seed** changes the landscape. Return to the same seed to find the same named places. Ride with the same game version online so the whole room gets matching landmarks. Each machine animates animals locally in response to nearby riders.
- Arch pillars and big rock spires can deflect a vehicle. Wildlife, small rocks, vegetation and camp props are passable. The new scenery is exclusive to Free ride. Timed courses, Freestyle and rescue keep their existing routes.

## Sandworm hunts in 0.22.0

**Ride setup → Sandworms** turns on the hunt for free ride. You can also change **Pause → Sandworms** during a ride. Hold **View** on a controller or **H** on keyboard for about one second to switch during a ride. A tap still toggles the HUD. The shortcut follows your HUD binding. Turning it off cancels an incoming attack. Worms are off by default.

- Watch for a moving ridge and listen for a low rumble. Heavy throttle and churning tires bring the next worm sooner.
- When the warning turns **orange**, change your line. The worm has committed to where it expects you to be. Dodge its mouth to escape. A hit throws the vehicle and uses the usual recovery controls.
- Solo and split-screen free ride support hunts. Each player in an internet room can opt in separately. Riders with hunts on can see up to two nearby friends’ worms. Only your own hunter can strike you. Timed events, rescue, Private pair and LAN stay clear.
- **Pause → Vibration** offers Off, Light, Adaptive and Strong. Adaptive keeps the controller quiet at a crawl, with short pulses for wheelspin and heavier landings. **Shake** controls camera motion separately.
- Listen for the gearbox, exhaust lift, UTV boost release and loose material hitting the chassis. Nearby riders pan across the stereo field and change pitch as they pass.

## Ride together in 0.21.0

- **Multiplayer → Online free ride → Create ride** starts an unlisted ride immediately. Send the four digits in the ride menu to friends. Select **Join with code** to enter them. Anyone with the code can join.
- **Create public ride** lists a generated name and current rider count under **Browse rides**. There are ten seats in total. The creator can leave and the room stays open until the last rider leaves.
- **Pause → Teleport to rider** lists vehicles and distances. Select a rider to arrive on clear sand near them. These rooms keep running while the menu is open.
- **Compact** free ride is 5.1 miles across, half the original width and length, centered on your drop zone. New offline profiles start on Open. To change an older choice use **Pause → Map size → Open**. Events, saved lines and the two-player Private pair and LAN modes keep the original coordinates.
- [Room guide, controller instructions and two-player options](docs/FRIENDS.md)

## Power slides and living dunes in 0.20.1

Take the Turbo UTV into Launch Valley. At about 25 mph, steer most of the way into a turn and squeeze the throttle fully. The rear tires can spin and slide without touching the brake. Ease off or steer into the slide to straighten up. The rear brake still works for a sharper entry. All six vehicles have quicker steering and can score a throttle slide in Freestyle.

Turn around and cross the line you just carved. A spinning tire strips sand from the shoulder and piles it into an uneven bank on the outside of the turn. The edges settle back into the track and both riders can feel the result.

Look for wind pumps, pennants, palms and patches of desert scrub around the drop zones. The landmarks are scenery you can pass through. There are more ridges between the big dunes. Timed events on the changed terrain start a new set of records, with the previous records kept in your save.

**Update both games before creating an invite.** Version 0.20.1 changes the terrain and how riders share the sand. [Ride with a friend](docs/FRIENDS.md)

## Closer riding in 0.18.2

- **Update both copies before joining.** The guest responds to your inputs locally, then blends in corrections as the host confirms them. The host still decides collisions, tow forces, crashes and tire cuts. Both riders see the same tracks.
- **Try a keyboard ride.** Open **Settings → Controls** from the garage or pause menu. Choose a driving action with the arrows or D-pad, press Enter or A, then press a new key or button. Conflicts swap automatically. Scroll to the last row to restore the defaults.
- **Cross the wind.** Ride off the graded start at Launch Valley. Areas of bare sand alternate with banks, pockets and ripples. The wind changes the height and softness under your wheels. Your saved tracks still load on top of the new ground.

## Wind-shaped sand in 0.17.0

- **Feel the ridges.** Drive off the prepared start at Launch Valley. The wheels climb small crests and drop into hollows. Dig through a ridge, turn around and cross the cut from the side.
- **Look across the surface.** At **Sunset**, the shadows help show how the short wind ripples break up around larger piles. The starter jumps and parking pads have gentler approaches.

## Shared dunes in 0.16.0

![The view from the MX 450 following a second player on Star Pass](docs/friends.png)

- **Ride the same ruts.** Both players should update. Dig a hole on the MX, move over, and have a friend run one front wheel through it. The changed surface affects suspension and grip. Vehicles can bump each other, too.
- **Pull a friend out.** Stop within 30 ft, click the left stick or press T to attach, then ease onto the throttle. Either rider can release. Internet and LAN rides share tracks until you leave. Your offline tracks return afterward.
- **Look back from a ridge.** The outer layer keeps tracks visible out to roughly 475 ft in clear sight. Smaller dunes fill some of the broadest gaps between ridges.
- **Multiplayer → Online free ride** supports four-digit rooms and the original two-player connections. [Invite codes, LAN and what syncs](docs/FRIENDS.md).
- **Swap vehicle** in the pause menu during free ride. Use left and right to choose, then A or Enter to confirm. You keep your location and tracks. Local split screen has separate choices for each player. Swapping releases the tow line and restarts the replay buffer.
- **Dig a line.** Roll across a patch, then spin the tire in your own tracks. The tread breaks up the packed surface. Look for the lighter shoulders, shadow in the rut and loose grains falling back in. Slower tires sink further into dry sand.
- **Land sideways.** A wheels-first landing in the Sand Rail can skid and straighten out. Landing on the cage or catching a buried wheel can still roll you.

## Workshop and driving tips

- **Workshop** has five motors and five power maps per vehicle. Try **Big bore + Holeshot** for a sharp launch or **Race build + Unlimited** for maximum output. Inspect horsepower, pull relative to stock and time to full throttle as you tune.
- **Star Pass** is a good place to compare steering. Hold RT, steer halfway and tap A, then try a full-stick slide. Brief hops no longer cancel a powered drift. Steering changes your actual path even on fast runs.
- **Launch Valley** has deeper cuts, taller banks and more spray under load. Hold both triggers, steer through the sand and release LT to drive through your trench. Loose walls can slump back in.

## Sand and the fleet in 0.13.0

Try **Turbo UTV → High Divide → Daylight**. Hold **LT + RT** briefly at the crest, release LT, then turn as you accelerate downhill. Open **Pause → Replay / Photo** to see the tires load the outside wall of the rut. Let the machine stop on a slope and watch sand settle at the bottom.

- The Turbo UTV and Trophy Truck have new cockpits, formed body panels, lights, wheel housings and race graphics. Look under the fenders in **Workshop → Walk around**.
- The Sand Rail 1600 has new panels, side nets, plumbing and an intake. The Dune Twin 350 has reshaped wings, controls, exhaust and a new saddle. The ATV 700 keeps its utility chassis and gains a winch, guards, lamps and a new cargo kit. All five share redesigned beadlocks and tread blocks.
- A sliding tire pushes a curved bank. Spin the tire in place and it cuts into the back of the hole. A fast stream of dry grains can scour a bank and carry loose sand past it. Damp clumps stay closer together. A slide can continue onto flat ground or stop against a second ridge.
- Small wind ripples flatten under tire pressure. Fresh shoulders show fractured edges, sheltered ground shows grit and the tires shade the sand directly under them. Close and distant views use different levels of detail.
- Existing rides, tracks, tunes and controller settings carry over. Both players use the same changing terrain.

## MX 450 in 0.12.0

Pick **MX 450 → Launch Valley** and choose daylight. With the bike stopped, hold **LT + RT** for a second or two. Keep RT down and let go of LT. Watch the rear tire climb out, then open **Pause → Replay / Photo** and orbit the launch. Use the left stick to go back through the spray.

- The rebuilt MX has moving fork tubes, a linked rear shock, new wheels and printed plastics. Try a paint change in the workshop. The rider has fitted gear, mirrored goggles and buckled boots.
- The dense stream behind the tire follows the sand dug from the rut. Smaller grains scatter, dust filters the light and material settles back into the ground. Both players see the spray.
- Wind ripples and scanned sand details break up the surface. Look for crushed ridges in the tread, broken edges along the banks and windblown grass in low pockets. Try **Wild Dunes** at sunset to see the distant ridges.

Your existing rides, tracks and vehicle settings carry over. This release focuses on the MX and the environment. The other five machines keep their existing body models.

## Deep Sand in 0.11.0

- **Dig, then cross the same line.** Try a full-throttle burnout on the MX. Watch sand roll back over the hard floor when you let go. The next tire can spin in the loose refill and then hit the firmer bed. The effect survives a save. Drier pockets throw a wider fan of dust. Deeper, damper sand holds together in clumps.
- **Ride from morning to night.** Set **Weather → Day cycle** in the garage or pause menu. In 12 minutes the sun crosses the dunes, the lamps switch on and the moon gives way to sunrise. The clock follows the desert through saves. Both riders see the same moving cloud shadows.
- **Inspect the machines.** Use **Workshop → Walk around** for the MX powertrain, tire markings, brake hardware and hoses. Check the half-shafts and suspension in motion on a four-wheeler.
- **Watch a landing.** In Launch Valley, ride the first two jumps. Pause and open **Replay / Photo**. From the side, watch the rider prepare for the lip, extend for the landing and absorb the load. You can scrub back across a crash.

This build reads tracks from 0.9 and 0.10. Older builds cannot read a desert after it has been saved with the new buried layer.

## Wind and Tread in 0.10.0

- **Read the sand.** A loose bank catches light differently from a packed rut. Ride the same line twice to feel the firmer floor. Compare a slow pass on knobs with a paddle tire, then spin the rear wheel to smear the prints.
- **Come back later.** Mark your start, ride away, then return. Both riders share the same cuts. Pausing or exiting saves the heights, packing, moving sand and progress of local wind erosion. Track files from 0.9 still load.
- **Look closer.** The MX has brake calipers, rotating discs, a sprocket and a chain that follows the suspension. On all six machines, wheel load and slip drive sand pickup, and airborne wheels can shed grit. The daylight sky, dune lighting, paint, metal and rider materials have been updated.
- **Try a photo.** Start at Wild Dunes in Day or Sunset. Turn across the slope and open Replay / Photo to see the lip, displaced sand and tread marks from a low angle.

## Steering and jumps

- **Carve at speed.** All six vehicles turn more sharply at speed. Ease the stick over to pick a line, or use full lock for a tighter turn.
- **Choose your slide.** The rear brake no longer asks for a specific drift angle. Try the same corner with different amounts of steering, throttle and rear brake. Soft sand lets the rear step out farther. Unwind early to avoid catching a tire broadside.
- **Ride the new dunes.** The desert keeps its full footprint with lower ridges and closer crests. Try the four smaller jumps in Launch Valley, then head to Kite Ridge or Wall Run for bigger air. Timed courses use fresh records and ghosts for the new terrain. Your earlier runs stay on disk.

## Sliding and digging

- **Drift at Salt Flats.** Build up to about 40 mph, turn and tap **A** to kick the rear out. Hold **A + RT** to keep sliding under power. Steer the other way to switch sides, or release A and unwind the steering to straighten out. Lifting off RT lets the rear brake slow you down. Free ride shows the drift angle. In Freestyle, sideways travel earns points.
- **Climb Wall Run.** Snap **RT** open halfway up the face. The rear tire spins and throws sand while you keep gaining speed. Try the same hill with a gradual squeeze or paddle tires for more grip.
- **Carve a trench in Launch Valley.** Coast across loose sand, then accelerate back along your tracks. Watch **RUT** above the odometer to see how deep the rear tires cut. Slide across the trench to push up a bank, or reverse through it to dig deeper.

## Air tricks

Try the **MX 450** on **Wall Run**. Keep the throttle open up the hill. Chase and Wide now tilt up the face and ease over the lip with you. At takeoff, try one of these moves.

| Move | How to ride it |
|---|---|
| Backflip | Pull straight back just after leaving the lip. On the MX, start with about 1.6 seconds of input, then center the stick and watch the landing. Push forward for a front flip. |
| Barrel roll | Hold either bumper for about 1.9 seconds on a long jump. A tap makes a small bank adjustment. |
| 360° spin | Move the stick sideways after takeoff and hold for about 1.9 seconds. In Assisted mode a banked turn carried over the lip keeps steering your line. Center the stick and push it sideways again to start a spin. |

Timing changes with takeoff pitch, vehicle and wheel speed. **Assisted** helps line up an upright landing when you release the controls. **Ballistic** leaves the flight path and leveling to you. Neither mode catches an upside-down bike.

## Dune Playground

For a quick two-player race, highlight **Half-mile drag** in **Multiplayer → Split screen**. Press **RB / E** and choose **Layout → Side by side**, **Player 1 → Turbo UTV** and **Player 2 → Trophy Truck**. Return to the top and press **Start event**. After the other player joins, hold RT through the countdown. Keep the flags on either side of you.

| Activity | Goal |
|---|---|
| Free ride | Ride any setup, shape the sand and tow one another. |
| Half-mile drag | Race 2,640 ft on the Salt Flats. Each rider sees a 0–60 time and speed through the last gate. |
| Valley sprint | Follow five gates across the jumps at Launch Valley. |
| Hill climb | Get through three gates at Wall Run. If neither rider reaches the crest in 30 seconds, the highest climb inside the course wins. |
| Freestyle | Score with drifts, clean landings, moving wheelies and stoppies over 60 seconds. Whips, spins, rolls and flips earn extra points. |
| Follow the leader | P1 lays ten flags by riding. P2 follows them in order, with 15 more seconds after P1 places the last flag. |
| Build a course | Pick a drop zone. P1 places up to 24 gates with D-pad right or F. Undo with D-pad left or Backspace. Leave roughly 50 ft between gates. After two gates, use **Pause → Save and race**. |
| Custom race | Return to a saved course on this seed. Saving a new course replaces the previous one on that seed. |

A finish earns credits. Spend them on the three display trophies under **Workshop → Badges**. All vehicles and tuning choices are available immediately. Use **Pause → Retry event** for a fresh countdown, or Y after an event ends. In solo timed races a cyan ghost shows the fastest recorded run. Recovering during the run disqualifies that attempt from the record. Toggle **Ghost** in the pause menu for the next attempt.

Choose **Free ride** or **Freestyle** and try the six new **Drop zone** locations. Start on the lip of **Titan Bowl**, hit the five jumps at **Kite Ridge**, explore **Red Narrows**, or visit **Beacon Camp** at night. **Wall Run** and **Salt Flats** are open for practice. Tents, lights and flags are scenery. Tires follow the solid rock and sand under them.

**Weather** is available in the garage and during a pause. Choose Day, Sunset, Night, Sandstorm, Dusk ride or Day cycle. Dusk ride goes from warm light to a starry sky in three minutes. Lights switch on automatically. Wind, dust and visibility change together in a storm.

## Tow rescue

Choose **Tow rescue** in the garage, then join with a second controller. Use left and right to choose a 30 ft practice pull with a Sand Rail, a 90 ft pull out of Titan Bowl with a Turbo UTV, or a 180 ft haul through Beacon Camp with a Trophy Truck. Player two starts buried in a utility quad. Each challenge supplies stock machines and its own terrain, leaving free-ride setups and tracks alone.

1. Either player clicks the **left stick** (T or U on the keyboard) to attach the strap. This starts the timer.
2. The lead driver takes up slack and accelerates. The quad releases the brakes and can add throttle. Watch the tension bar and ease off if it turns orange.
3. Tow the quad through the checkered flags while still connected. The game saves your best time per course and your total number of rescues.
4. Press **Y** to retry or **Pause → Swap roles** to start fresh with the other driver. Choose **Garage** to return to your desert.

In normal two-player free ride, drive within 30 ft and slow both vehicles below 3 mph. Click the left stick to hook up or release any pair of machines. A crash, recovery or excessive strain can disconnect the strap. If you get stuck alone, press **Y** to recover.

## Pick a line and tune your ride

The first launch rolls a random **Dune seed**. Highlight **Drop zone** to scout the view, then use left and right to choose a start. **Wild Dunes** finds a different downhill line for each seed. The six original training and sightseeing locations keep familiar approaches. To get a new desert, highlight **Dune seed** and press A or Enter. Left and right step through adjacent seeds. Changing seeds selects Wild Dunes and restores the tracks for that seed if available. The game remembers the seed. Try 074105 for the descent in the preview.

Watch for wind lifting loose sand off the ridges. Both players see the same gusts. The wind carries tire spray and tugs at airborne sand. Park on a crest to hear the wind between gusts.

The engine follows throttle, load and gear changes. Both riders have their own engine, exhaust and tire sounds, even on matching vehicles. Use **Pause → Audio** to mute the game.

Choose **Workshop** in the garage. In split-screen select the rider first. Change the vehicle, tires, motor, power map, suspension and pressure with left and right. The vehicle preview, engine power and bump travel reflect your selections. Choose **Done** or press B to save. **Restore stock** resets only the selected model for that rider.

- **Tires** — All terrain for mixed ground, Paddle for loose sand or Hardpack for lower rolling resistance.
- **Motor** — Stock, Torque, High rev, Big bore for low-end pull or Race build for peak power.
- **Power** — Standard, Mellow, Race, Holeshot for a quick response or Unlimited for maximum output. On the rail, UTV and truck, Unlimited also shortens the first five gears for a stronger pull through loose sand. Sixth gear stays the same.
- **Suspension** — Standard, Plush for longer travel or Firm for less movement under braking and acceleration.
- **Pressure** — Standard, Low for a broader footprint and more flotation, or High to dig further into loose sand.

Select **Gearbox → Manual** for a six-speed sequential box. D-pad up and down shift one gear. Hold the right stick button to open the clutch. The gearbox rejects downshifts that would over-rev the engine. Launch assistance is still active. The Race map raises peak output and extends the gearing. Race build plus Unlimited gives the highest peak power.

Choose a **Paint** color, **Wheels** finish and **Exhaust** note. Select **Walk around** to inspect the vehicle on the workshop floor. Move with the left stick or WASD and look around with the right stick or arrow keys. Press B or Esc to return.

## Replay and photos

Choose **Pause → Replay / Photo** to review the last 12 seconds. Press A or Space to pause playback. Scrub with the left stick or arrow keys, orbit with the right stick or WASD and zoom with the triggers or Q and E. Click the left stick or press T for normal or half speed. Switch riders with X or C. Hide controls with View or H. Press Y or R to save a clean PNG, then B or Esc to return to the paused ride.

Photos live in Godot’s `user://photos` directory. The usual location on SteamOS is `~/.local/share/godot/app_userdata/Slipcrest/photos`. On macOS look under `~/Library/Application Support/Godot/app_userdata/Slipcrest/photos`. Replay shows the recorded riders, vehicles and spray over the sand as it looked when paused. Track depth stays fixed during playback. Towing hardware is hidden.

## First ride

Start in **Launch Valley** and hold the throttle straight through the first ridge. Pull back gently to raise the front wheel, then release the stick as you approach the landing. Turning the front wheel too far on touchdown can send you sideways. Brake before the crest to keep the jumps short.

For a bigger descent, select **Drop zone → High Divide**. Ride out along the crest and steer in the air to move your landing left or right. The triggers adjust your forward speed. Choose **Pause → Air steering → Ballistic** to keep pitch, yaw and roll without changing your flight path with the controls. **Assisted** is the default for both players.

Try a **whip** on a long jump. In Assisted mode hold A and steer sideways for about a second, then release both to line up the landing.

Try **Mark start** on a soft stretch of sand. Accelerate, come back to your mark and ride your own line. The floor packs down as the rut deepens. Both riders can feel the firmer bottom and the raised banks.

A tire sliding broadside plows a ridge of sand ahead of its sidewall. Catching that bank can throw the rider. In the air, tap **LB** or **RB** for a small roll correction and release early to level out.

Snap the throttle open on loose sand. The rear tire spins faster than the bike travels, throwing a fan of sand before it hooks up. Roll the throttle on gently or fit paddle tires for a cleaner launch. For a **rolling burnout**, overlap RT and LT at low speed, then release LT. Keep your thumb off the rear brake.

Every loaded tire moves sand as it rolls, spins or slides. **RUT** shows the deepest rear contact in inches below the original surface. Repeat a line to cut deeper. Packed or damp sand resists the tread, loose banks fall back in and a wheel that loses contact stops cutting.

For a **standing burnout**, hold **RT + LT** or **W + S** at rest. The front brake holds while the rear tires spin. Steer to sweep an arc, then release the brake and keep the throttle open to climb out. Try crossing the other player's ruts at an angle. Holding a burnout for too long can bury the driven axle. On a steep slip face, a heavily loaded tire can start a small slide. Wind gradually softens old tracks as you ride.

For a **wheelie**, roll forward, hold the throttle and pull the left stick back. Feather the stick to balance. Ease off or tap the rear brake to lower the front tire. Holding all the way back will throw you over the rear axle. For a **stoppie**, build speed, release the throttle, brake and push the stick forward. Use the bike or either quad. A hard impact can throw the rider clear and send the chassis tumbling independently. Drivers in the rail, UTV and truck stay inside their cages. Wait about four seconds to respawn or press Y to recover now.

Use **Pause → Mark start** on the ground to remember each rider’s position and heading. **Restart line** returns both riders to those spots at rest. The previous tracks stay in the sand. The garage offers **Drop zone → Marked line** for the matching rider count. A new mark replaces the previous one on that seed. Swap the split direction during a ride with **Pause → Split**. The Performance graphics option reduces geometry and effects costs while retaining the selected resolution policy.

These are the defaults. Each keyboard layout has its own bindings. Gamepads share one button layout. Sticks and triggers keep their analog functions. Menu navigation, workshop inspection and replay use fixed controls. During a solo or online ride, use either keyboard layout or a gamepad to take control. In split screen each rider keeps the device they joined with.

| Action | Gamepad | First keyboard layout | Second keyboard layout |
|---|---|---|---|
| Throttle / brake then reverse | RT / LT | W / S | ↑ / ↓ |
| Standing burnout / pivot | RT + LT | W + S | ↑ + ↓ |
| Steer on the ground or yaw in the air | Left stick left / right | A / D | ← / → |
| Nose up / down | Left stick down / up | Q / E | I / K |
| Lean or roll in air | LB / RB | Z / X | J / L |
| Rear brake / whip in air | A | Shift | P |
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

A disconnected controller pauses the game. Use a free device to confirm the replacement. Use **Pause → Vibration → Off** to disable all controller pulses. Some keyboards limit the number of simultaneously held keys.

The game saves rider settings, distance, speed, best airtime and rescue results in Godot’s `user://riders.cfg`. Free ride saves ruts, buried floors, banks, compaction, the desert clock and your marked line when you pause or quit. Under `user://riders-tracks/`, the eight most recently saved deserts keep up to 32,768 modified patches each, about 16 ft across per patch. The oldest patches expire when the patch count or 192 MiB compressed archive limit is reached. Distant compressed patches stay unchanged until you ride back. Wind acts during play. The terrain stays still between sessions.

## Work on the game

Slipcrest 0.34.0 runs the game in C# and keeps three GDScript files for drawing the HUD.

Start with the [source map and architecture](docs/ARCHITECTURE.md). Development requires **Godot 4.7 stable .NET**, **.NET SDK 10** and Python 3. The checkout includes prepared meshes, textures, audio and height data. Set `GODOT` to the editor executable if it lives outside the usual search paths.

```sh
tools/check
tools/godot
```

`tools/check` builds the C# simulation, imports the project and runs up to three headless suites at once. Use `tools/check multiplayer` for a targeted pass or `SLIPCREST_TEST_JOBS=1 tools/check` for a serial run. After changing C# you can run `dotnet build Slipcrest.csproj` before launching a scene or a single test. The Godot editor opens `project.godot` and C# editors can open `Slipcrest.sln`.

Use matching **.NET export templates** with `tools/package linux`, `tools/package windows` or, on a Mac, `tools/package all`. Packages under `build/dist` include the runtime. Players can extract the entire package and play without installing an SDK. The [SteamOS install notes](docs/STEAMOS.md) cover registration and artwork. See the [simulation notes](docs/ENGINE.md), [validation instructions](docs/TESTING.md) and [asset credits](docs/CREDITS.md).

## Build and release

[Tests](https://github.com/GriffinBoris/slipcrest/actions/workflows/tests.yml) and [Build Slipcrest](https://github.com/GriffinBoris/slipcrest/actions/workflows/release.yml) run independently on pull requests and pushes to main. Use **Run workflow** on either to rerun it separately. The build exports SteamOS, Windows x64 and macOS and runs a smoke check on each target. Both workflows install the .NET SDK. The tests workflow skips export templates. Both jobs can reuse [imported textures](docs/TESTING.md#build-and-test-time). The Mac and Windows smoke jobs each download their own package. SteamOS checks the complete set of files, including archive checksums.

Before tagging, set both version fields in `export_presets.cfg` and `config/version` in `project.godot`. Write one to three release highlights of up to 72 characters each in `tools/steam/notes.txt`. The package step generates `update.json` for Gaming Mode. A matching `vX.Y.Z` tag runs tests and packaging concurrently. Publishing requires the full suite and all three platform checks. Only the publication job can write releases.
