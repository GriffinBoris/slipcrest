# Ride together

![An MX 450 and a Turbo UTV on Star Pass](friends.png)

Each rider gets a full screen and their own camera. All players should [install or update Slipcrest](STEAMOS.md) before joining, including for a LAN ride. Choose your machine and parts in **Workshop**.

Everyone needs the same build to share terrain. Use 0.33.2 on every device for Kestrel Coast and Sundial Canyon. Use **Garage → Updates** to compare versions. Internet rides require a successful stable release check. A known update must be installed before any ride, including a LAN ride. If a version warning appears, leave the ride, update both copies and create a new invite. Older builds can miss vehicles and tracks.

**Kestrel Coast in the development build** can be picked directly under **Multiplayer → Online free ride**. Move up from **Create ride** to **Drop zone**. From Launch Valley press right once for **Kestrel Beach**, twice for **Alder Flats** or three times for **Whaleback Dunes**. Press **A / Enter** to return to Create ride and confirm again. Friends join at the same drop. The solo setting stays as you left it. Private pair and LAN still start at Razorback for a coastal selection.

**On 0.33.2**, highlight **Single Player → Free ride**. Press **RB / E** for setup and go down three rows to **Drop zone**. From Launch Valley move right once to Kestrel Beach. Back out twice to the garage and create an online free ride. Everyone starts at Razorback. Ride north through the dunes, or use **Pause → Teleport to rider** once a friend is there. In **Pause → Desert map → Places** press up three times from Current position to find Kestrel Beach. Press **A / Enter** to share a pin. If you started too far away to see the coast, create a new room with the coastal selection.

You can ride **Heron Wash** and race **Heron Fork** solo or in split screen. With that drop selected, creating a room, a private pair or a LAN ride starts everyone at Launch Valley. Choosing another supported drop still works. The east district stays dry during shared rides. Leaving restores your local drop and tracks.

In development, **Pause → Map** is directly below **Resume**. Press up from Resume to **Leave ride**. In the delivery district the Online tab also has **Return to solo**, which lets you keep riding in Copper Run. These labels are different on 0.33.2.

## Internet rooms

Choose **Multiplayer → Online free ride** in the garage. Each room has ten seats including the creator. You can ride immediately, even while waiting for others.

1. Pick your machine, drop zone, weather and seed. **Create ride** starts an unlisted session. **Create public ride** adds the session to the public browser.
2. Share the four digits shown above the ride and in the pause menu. Friends select **Join with code**, type the four digits or use left/right to move and up/down to change each digit, then press **A** or **Enter**. Keep leading zeros.
3. To find a public session instead, select **Browse rides**. Each row shows its generated name and rider count. Select a room with free seats and confirm. The list refreshes every three seconds.
4. Open **Pause → Teleport to rider**. Choose a rider by number, machine and distance. Confirm to arrive at rest near them. A jump releases your tow. If the rider leaves or there is no safe landing spot, select another rider. The ride continues while you browse.

Codes are reusable and easy to guess. Anyone who knows the code can enter an unlisted room. Use **Private pair** below when you want to approve the other person. A room ends when its last rider disconnects. A rider can return with the same code while someone else stays. A relay restart ends all current rooms.

Nearby riders exchange wheel contacts as they ride. A new arrival receives recent cuts. When many packets arrive together, the game keeps each rider’s cuts in order and serves nearby riders first. In groups of five or more, a busy client can deposit distant ejecta into the banks immediately. Local tires always use the full solver.

During online free rides, the lowest connected rider ID sends occasional height and compaction samples near other riders. The receiver gradually adjusts existing tracks, skipping fresh wheel marks and the ground within about 13 feet of the player. Rejoining clears stale work. Small differences in settled sand can remain. Each rider simulates their own vehicle and sees smoothed movement for others. For the original two-player host simulation and exact terrain replay, choose Private pair or LAN.

### Online races and tag

Select **Multiplayer → Online races & tag** to create a private ride or enter a four-digit code. See [the riding guide](../COPPER-RUN.md) for Copper Run activities. Regular rooms and Copper Run rooms use different vehicle and ground data. Everyone must enter the same mode.

### Riding together in Open Desert

Pick a callsign under **Preferences → Profile → Ride name**. Your seat number distinguishes riders who pick the same name.

- **Pause → Map → Places** lets you share a pin. Select a friend's pin and press **A / Enter** to follow it. Pin your current position to clear your route. In development builds **X / C** takes you to a named drop on this tab. The three coastal drops are first, even if the room started in an eastern park. Detach the tow and finish or leave your challenge first. Rider pins and timed trails only offer route guidance online.
- **Pause → Teleport to rider** opens the roster. Press A or Enter to meet a rider, or X or C to watch them. Pause to return. Detach the strap and leave any active challenge before watching.
- After a temporary connection loss, the game makes up to three attempts to rejoin the same ride. The room must still exist and have a free seat. Your vehicle stays where you left it. A successful reconnect gives you a new rider ID and clears towing and your challenge entry. If the creator reconnects, that new seat cannot replace the creator's camp.

### Room challenges

Use four-digit Internet rooms for these. The organizer can be any rider. One challenge runs at a time and everyone else can keep riding.

1. Open **Pause → Challenge**. Use left and right to choose a type and **A** or **Enter** to confirm.
2. For a climb, drag or rescue, that marks your start. Ride 100 ft or more and press **Place gate** (default **D-pad right** or **F**) or choose **Pause → Set finish**. **Undo gate** cancels the start. You'll line up back at the start. Jumps and hill control open immediately.
3. Friends choose **Pause → Join challenge**. For a race this puts their vehicles on the grid. Once everyone is in, the organizer selects **Pause → Start challenge** for a four-second countdown. Open invitations time out after two minutes.
4. Check the standings in the ride menu. The organizer can offer a **Rematch** on the same line for 25 seconds after the results. Riders opt in again. Resetting, swapping or teleporting withdraws your active entry. If the organizer leaves, everyone can keep riding.

| Challenge | How to score |
|---|---|
| Hill climb | Fastest finish between the flags. Watch the remaining elevation as you climb. |
| Drag race | Fastest finish with speed at the finish line in mph. |
| Long jump | Land the longest clean jump anywhere in 60 seconds. |
| King of the hill | Earn uncontested time within 43 ft of the marker over 60 seconds. |
| Tow rescue | Cross the finish with your strap attached to another entrant. Both riders must join. Line up nearby and use Tow / Release to connect. |
| Tag | Avoid being the carrier. Bump another entrant to hand it off, then allow two seconds before the next transfer. |
| Infection | Avoid infected riders. Contact spreads the infection. Most time uninfected wins. |
| Convoy | Stay within 120 ft of the moving organizer. Both earn time while riding together. |
| Stunt jam | Land spins and jumps, hold wheelies and slide under control for 60 seconds. |
| Gate race | Visit each gate in order before crossing the finish line. |

For **Gate race**, choose a start, ride at least 50 ft and use your bound **Place gate** button. Repeat for up to 16 gates. Use **Undo** to remove the last gate. Finish at least 50 ft past the last gate and at least 100 ft from the start with **Pause → Set finish**. Invite riders and start the countdown.

Race time is capped at 150 seconds. Scores are timed on each rider's machine and shared with the room. These are friendly standings. They grant no credits and leave solo course times alone.

### Reopen a camp

The original creator of a **Create ride** session can choose **Pause → Save camp** to replace their local checkpoint. This saves the terrain, desert clock, seed, weather, drop zone and creator position. Next time, choose **Multiplayer → Online free ride → Reopen camp** on that machine and share the new four-digit code. Friends start at the drop zone and can teleport to you. Save again before leaving to keep the next session's work.

The creator loads full-resolution sand. While the creator is connected, older patches stream gradually to returning riders near their vehicles with compressed height and compaction. Deep pits and high banks use extra height precision. A sparse tile can retain all 128 × 128 samples. Dense tiles can be reduced to 24 × 24 samples to stay within the room message budget. Fine tracks and compaction can differ. Live wheel contacts take priority over the older snapshot. Camps do not save a roster, scores in progress or tow connections. Public rides cannot load or save a camp.

### Optional sandworms

On 0.22.0 or later, switch **Sandworms** on in the garage or an internet room’s pause menu. Only your own hunter can knock you over. With the setting enabled, you can see up to two friends’ nearby attacks. Disabling hunts clears the creatures from your view. Teleporting or swapping vehicles cancels the incoming attack on you. The two-player Private pair and LAN modes do not run hunts.

## Private pair

On either of the top two rows in **Multiplayer → Online free ride**, press left or right until **Private pair** appears. This two-player mode keeps the original invitation flow.

1. The host picks the drop zone, weather and dune seed. Choose **Create ride**.
2. Send the eight digits privately. The invite works once and expires after five minutes.
3. The guest opens **Join with code** on **Private pair**. Type the digits or use the D-pad. Left and right move the cursor, up and down change a digit. Press **A** or **Enter** to join.
4. Compare the four-digit **match number** on both screens. The host presses **A** or **Enter** to accept if the numbers match. If they differ, decline and create a fresh ride.

Both games connect out to the GriffLab relay over HTTPS port 443 using secure WebSockets. Internet play requires no Steamworks account, VPN, port forwarding or extra app. The relay handles the invite, the host's world settings, vehicle selections and ride updates. It can see the traffic it forwards. The game keeps your offline save files on your machine.

If an invite expires, either player declines or the connection drops, create another ride. If the relay is unavailable, local split screen and LAN play still work.

## Play on one network

Use left or right on either row to change **Internet** to the shared private network. The host chooses the address on that network. The guest enters the 16-digit code. The host checks the guest's address and accepts. Keep this mode on trusted networks. It uses UDP port 42963 and has no built-in encryption. A guest Wi-Fi network that isolates devices can block it.

## Playing on a keyboard

Use the arrow keys to select a row, **Enter** to confirm and **Esc** to go back. Both the number row and the keypad work for invite codes. Pick **Controls** to change driving keys. Press Enter on an action and tap the new key. Esc cancels capture. Assigning a key already in use swaps the two bindings. Changes are saved on this machine.

Use **W / S** to accelerate and brake, **A / D** to steer, **Shift** for the rear brake, **C** for camera, **T** for towing and **R** to recover. Hold W and S together to dig. The arrow-key layout works too. See the [full control table](../README.md) for the defaults. You can use the keyboard even if you created or joined the ride with a controller.

## During a ride

- Use **Pause → Swap vehicle**, choose with left or right, then press **A** or **Enter**. The new machine starts at rest where you were. It uses your workshop setup. Your friend stays in the ride and sees the change.
- In a room, match the rider number above a vehicle to the teleport list. In paired rides follow the cyan arrow. Pausing takes your feet off the controls and slows your vehicle. Your friend can keep riding and can still bump or pull you.
- In paired play, the guest responds to steering and throttle immediately and reconciles with the host as updates arrive. Contact with another vehicle, a taut strap or a deep rut can still cause a correction. During a long interruption the vehicles stop predicting until the link catches up.
- New rides start on fresh sand unless you reopen a camp. Leaving restores your offline tracks and garage. Your rider log keeps room milestones. Private pair and LAN use the base workshop parts and trim. Advanced tuning and room challenges are available in four-digit rooms.

## Try a recovery

1. Hold the throttle and brake on the MX until the rear tire digs in. Your friend can feel the hole in the suspension, catch the berm or get stuck in it too.
2. Bring the other vehicle within **30 ft** and slow both to **under 3 mph**. Leave room between the vehicles. A collision can shove or crash either rider.
3. Use **Tow / Release**. The defaults are a click of the **left stick**, **T** or **U**. Wait for the strap to appear. Take up the slack gently and watch the pull gauge. A hard yank can snap the strap.
4. Either rider can click again to release. Swapping vehicles, crashing or resetting also detaches the strap.
