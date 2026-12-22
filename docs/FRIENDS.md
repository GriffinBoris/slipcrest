# Ride together

![An MX 450 and a Turbo UTV on Star Pass](friends.png)

Each rider gets a full screen and their own camera. All players should [install or update Slipcrest](STEAMOS.md) before joining, including for a LAN ride. Choose your machine and workshop upgrades under **Rider 1**.

Both riders should install 0.24.0 or newer. Use **Garage → Updates** to compare versions. Internet rides require a successful stable release check. A known update must be installed before any ride, including a LAN ride. If a version warning appears, leave the ride, update both copies and create a new invite. A compatible build difference allows you to continue riding.

## Internet rooms

Choose **Play Online** in the garage. Each room has ten seats including the creator. You can ride immediately, even while waiting for others.

1. Pick your machine, drop zone, weather and seed. **Create ride** starts an unlisted session. **Create public ride** adds the session to the public browser.
2. Share the four digits shown above the ride and in the pause menu. Friends select **Join with code**, type the four digits or use left/right to move and up/down to change each digit, then press **A** or **Enter**. Keep leading zeros.
3. To find a public session instead, select **Browse rides**. Each row shows its generated name and rider count. Select a room with free seats and confirm. The list refreshes every three seconds.
4. Open **Pause → Teleport to rider**. Choose a rider by number, machine and distance. Confirm to arrive at rest near them. A jump releases your tow. If the rider leaves or there is no safe landing spot, select another rider. The ride continues while you browse.

Codes are reusable and easy to guess. Anyone who knows the code can enter an unlisted room. Use **Private pair** below when you want to approve the other person. A room ends when its last rider disconnects. A rider can return with the same code while someone else stays. A relay restart ends all current rooms.

Nearby riders exchange wheel contacts as they ride. A new arrival receives recent cuts. Distant tracks are sampled less often and the exact shape of settled sand can vary between machines. Each rider simulates their own vehicle and sees smoothed movement for others. For the original two-player host simulation and exact terrain replay, choose Private pair or LAN.

### Optional sandworms

On 0.22.0 or later, switch **Sandworms** on in the garage or an internet room’s pause menu. Only your own hunter can knock you over. With the setting enabled, you can see up to two friends’ nearby attacks. Disabling hunts clears the creatures from your view. Teleporting or swapping vehicles cancels the incoming attack on you. The two-player Private pair and LAN modes do not run hunts.

## Private pair

On either of the top two rows in **Play Online**, press left or right until **Private pair** appears. This two-player mode keeps the original invitation flow.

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
- Each Internet or LAN ride starts on fresh sand. Both riders can change it. Leaving restores your offline tracks, garage and records. The shared tracks last for this ride only. Scored events and replays remain local.

## Try a recovery

1. Hold the throttle and brake on the MX until the rear tire digs in. Your friend can feel the hole in the suspension, catch the berm or get stuck in it too.
2. Bring the other vehicle within **30 ft** and slow both to **under 3 mph**. Leave room between the vehicles. A collision can shove or crash either rider.
3. Use **Tow / Release**. The defaults are a click of the **left stick**, **T** or **U**. Wait for the strap to appear. Take up the slack gently and watch the pull gauge. A hard yank can snap the strap.
4. Either rider can click again to release. Swapping vehicles, crashing or resetting also detaches the strap.
