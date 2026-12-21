# Ride with a friend

![An MX 450 and a Turbo UTV on Star Pass](friends.png)

Each rider gets a full screen and their own camera. Both players should [install or update Slipcrest](STEAMOS.md) before joining, including for a LAN ride. Choose your machine and workshop upgrades under **Rider 1**.

## Play from different homes

1. The host picks the drop zone, weather and dune seed. Open **Ride with friend**, leave **Internet** selected and press **Create ride**.
2. Send the eight digits privately. The invite works once and expires after five minutes.
3. The guest opens **Ride with friend → Join with code** on **Internet**. Type the digits or use the D-pad. Left and right move the cursor, up and down change a digit. Press **A** or **Enter** to join.
4. Compare the four-digit **match number** on both screens. The host presses **A** or **Enter** to accept if the numbers match. If they differ, decline and create a fresh ride.

Both games connect out to the GriffLab relay over HTTPS port 443 using secure WebSockets. Internet play requires no Steamworks account, VPN, port forwarding or extra app. The relay handles the invite, the host's world settings, vehicle selections and ride updates. It can see the traffic it forwards. The game keeps your offline save files on your machine.

If an invite expires, either player declines or the connection drops, create another ride. If the relay is unavailable, local split screen and LAN play still work.

## Play on one network

Use left or right on either row to change **Internet** to the shared private network. The host chooses the address on that network. The guest enters the 16-digit code. The host checks the guest's address and accepts. Keep this mode on trusted networks. It uses UDP port 42963 and has no built-in encryption. A guest Wi-Fi network that isolates devices can block it.

## During a ride

- Use **Pause → Swap vehicle**, choose with left or right, then press **A** or **Enter**. The new machine starts at rest where you were. It uses your workshop setup. Your friend stays in the ride and sees the change.
- Follow the cyan arrow and distance to find each other. Pausing stops your vehicle. Your friend can keep riding.
- Each game reconstructs the other rider's motion, tire cuts, roost and engine audio. Each simulates the sand locally, so individual ruts can differ. Friend rides start on fresh sand. Leaving restores your offline tracks, garage and records.
- Online and LAN play support two-player free ride. For a shared terrain simulation, collisions, towing, events and replays, play split screen on one machine.
