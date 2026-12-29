# Slipcrest delivery, motocross and games

Select **Single Player → Delivery route** to ride out of Copper Wells, **Red Basin MX** for a timed race or **Parks & games** to pick an activity. Press **Menu** or **Esc** to open the ride menu. Open **Workshop** there to change your build. Press up from **Resume** for **Return to garage** or **Leave ride**. On 0.33.2 use **Map → Return to garage** after exiting the room. Local split-screen is under **Multiplayer → Split screen** in the garage.

First use can pause while shaders compile. Balanced uses 85% internal resolution with spatial upscaling. Choose Native under **Settings → Preferences → Frame target** before starting to use Ultra or change quality while paused.

## Where to feel the new ground

Leave the truck lanes and approach the dunes at an angle. The wheels ride over wind deposits, with longer smooth stretches between small clusters of ripples. Low light makes the different heights easiest to see. Press **L** to change the light.

At Copper Wells, ride slowly across the truck lanes. The tires follow the raised shoulders and worn channels. In Red Basin MX, lean across the two winding grooves and feel the suspension climb back out. Both riders need this same build for online play. The two worn lanes get smoother where the truck passes. Try a standing burnout, then ease off and turn to see the torn edges of the rut. Follow the route to Iron Cut for loose rust-coloured stone, or choose **Games → Red Basin MX** for the red hardpack.

## First ride

1. Follow the poles and orange direction arrow. The blue arrow on the map shows your position.
2. Stop within 26 ft of Redwind Mill's service lane for just over a second. The crew fits the belt. The windmill turns, water runs and the trough fills. Back away slowly and watch the oryx approach.
3. Continue to Iron Cut. Stop to collect ore samples and watch the loading pile disappear. Take the samples back to Copper Wells. Shortcuts count. Fast travel skips the time record. The whole surveyed service loop is about 1.4 miles.
4. Open **Games** for Red Basin MX, the jump line, bowl, wall, ridge, speed test or truck tag. Switch to **Workshop** to tune the vehicle. In **Ride → Map**, use **A / Enter** for a waypoint and **X / C** to travel to a stop when riding solo. Choose Current position to clear a waypoint.

## Controls

| Action | Keyboard | Xbox layout |
|---|---|---|
| Ride or confirm | Enter | A |
| Ride menu | Esc or Tab | Menu / Start |
| Map | M | Menu, Down, A |
| Zoom | Left or Right | D-pad left or right |
| Pin / travel solo | Enter / C | A / X |
| Games or workshop shortcut | P or T | Menu, then RB or LB |
| Online shortcut | O | Menu, then LB from Ride |
| Switch menu tabs | Q and E or Tab | LB and RB |
| Select row and change tuning | Arrow keys | D-pad |
| Close menu | Esc | B or Menu |
| Throttle, brake, steer | W, S, A and D | RT, LT and left stick |
| Nose up or down | Q and E | Left stick down and up |
| Roll left or right | Z and X | LB and RB |
| Rear brake or whip | Shift | A |
| Camera, recover, look back | C, R, V | X, Y, B |
| Change lighting | L | Click left stick |
| Pause | Space | Click right stick |
| Toggle overlay | H | View |
| Balanced or Ultra | F | D-pad right while paused or watching the tour |
| Fullscreen | F11 | System controls |
| Watch tour | Ride → Watch the tour | Ride → Watch the tour |
| Return to garage | Esc, Up, Enter | Menu, Up, A |

## Ride with friends

1. Everyone needs the same version of Slipcrest. Open **Multiplayer → Online races & tag** and choose **Create ride**. Give your friends the four digits at the top right. Keep the code private. It is the only gate to the room.
2. Friends select **Join with code** and type all four digits including any leading zero. On a controller, press left or right to choose a digit and up or down to change it. Confirm with A or Enter.
3. Up to ten people can ride, one per machine. **Teleport to rider** moves you behind the selected player in free ride. Left and right cycle the targets. Each rider keeps their own controls and workshop.
4. On **Open challenge**, use left or right to choose Rider tag, Red Basin MX or Stunt jam. Confirm to invite the room. Others select **Join challenge** and the organizer selects **Start challenge**. The organizer can select **Close challenge** to return everyone to free ride. Anyone arriving after the countdown can watch or ride around. Open Online for the leaderboard.
5. Select **Online → Return to solo** to ride solo, or **Ride → Leave ride** to return to the garage. Other riders keep the room if the creator leaves. If the organizer leaves, the current challenge ends and someone else can start the next one.

In **Rider tag**, one person starts as it. Get close enough to bump another rider to pass it on. The new carrier has a two-second cooldown. Keep inside the flags. Most seconds free in one minute wins. **Stunt jam** scores linked tricks for one minute. **Red Basin MX** uses the same circuit as solo with separate grid slots and a 150-second limit. During a race, Recover returns you to your last gate with the clock still running.

Opening a panel parks your controls. In a room the world and clock keep moving. Tuning and rider travel are locked for active competitors. The solo delivery jumps and games are available after leaving the room. Only the two daylight presets are shared when creating a room.

Online play uses the existing GriffLab relay through an outbound secure WebSocket. No account or port setup is needed. Private competition rooms are separate from online free ride. Make sure everyone selects **Online races & tag** before entering the code.

## Play

- **Red Basin MX** is a two-lap time trial. Follow the dark sand between the flags. Clear the tabletop and the smaller step-up, ride the bank, then keep the bike straight over the rollers. Cross all 16 gates in order each lap. The solo clock starts with movement. Recover or change a setup to restart. The fastest two-lap time is saved.

- **Six Pack** rewards six consecutive jumps along the marked line. Start straight and aim for about 50 mph. The orange and blue flags bracket each lip. Pick Six Pack again to retry. The other freestyle areas include the steep bank at Wall Run, the bowl at Titan and Kite Ridge's lip sequence.
- **Freestyle** uses the vehicle's actual angular velocity and airborne time. Try a whip by turning with the rear brake in the air. Pitch through a flip, use roll for a barrel roll or yaw through a full spin. Hold a stable touchdown for 0.28 seconds to bank a trick. Wheelies, stoppies and sustained drift distance also earn points. Scores reset on a new activity or workshop rebuild.
- **Truck tag** is one rider against a computer-controlled truck in a flagged Salt Flats arena. Catch it first. Each touch reverses the chase, followed by a 2.7 second grace period. Spend more than 30 of the 60 seconds free to win. Going out of bounds turns you around. Select the game again for a rematch.
- **Salt Flats** measures 0–60 mph and peak speed. Launch from rest. Compare builds over the same stretch. The workshop's calculated speed at redline assumes no wheel slip or drag.
- **Workshop** changes apply as you press left or right. In solo the clock pauses. A rebuild puts the new vehicle at rest where you parked. Keep a clear space around it when changing vehicle size. Six original vehicles are available, plus an Expedition 4×4 based on the Trophy Truck with a loaded roof cage, lamps, a marker flag, extra weight and shorter gearing. Starts at 110% pull and gearing by default. The settings span 80–150%. More torque can produce more wheelspin. Reset restores this demo's defaults.

## Saves

When you leave Workshop or quit, the game saves the selected vehicle and the setups for all seven vehicles. Finishing a solo MX race also saves your best time. These values are stored in Godot's user data folder for Slipcrest in `copper-garage.json`. A temporary file is checked before replacement. Invalid profiles fall back to stock settings. Restore defaults affects only the selected vehicle. Delivery progress, tracks and challenge scores last for the current ride. New sessions start with fresh sand.

## What moves and what is shared

The workshop, riding controls, suspensions and timing use the same 120 Hz physics in solo and online. Live tire strokes change the height and compaction other riders encounter. The game sends wheel contacts and release velocities. It draws fine dust, flying grains, foliage motion and wildlife locally. Network delay and load can produce differences in individual grains or old distant tracks. Scores are meant for friendly competition.

The district includes a service truck, oryx, birds, a wind pump, an ore loader and the Red Basin timing station. The truck follows the road, yields to riders and changes behavior for solo tag. It has scripted motion. Soft plants, flexible markers, cables and decorative structures can be passed through. The workshop's Expedition is a modified Trophy Truck.

## Source and verification

From a source checkout, run `tools/godot --headless --import` once and `tools/godot` to play. Use `tools/check` for the regression suite, `tools/package all` to create local packages and `tools/check-copper-rooms` for multiplayer using a local relay. See [the testing notes](docs/COPPER-TESTING.md) for commands and limitations.

See the bundled asset credits for the ground and sand scans, sky, fonts, models and recordings.
