# Ride with a friend

![A Turbo UTV kicking up sand in front of the MX 450 in a two-machine ride](friends.png)

Each rider runs Slipcrest and gets a full screen. The game connects the machines directly over a trusted home network or a private Tailscale connection. No dedicated game server, router configuration or Steamworks account is needed.

## Set up the connection

- **Same home** — Join the same trusted home network. Wired and Wi-Fi devices can ride together if the router lets them reach each other. Guest Wi-Fi often isolates devices.
- **Different homes** — Both riders need Tailscale running and signed in. Use the [SteamOS setup guide](https://github.com/tailscale-dev/deck-tailscale) or the [macOS client](https://tailscale.com/download/mac). If you have separate accounts, the person creating the ride shares the host machine with the other rider using [Tailscale device sharing](https://tailscale.com/docs/use-cases/personal-or-at-home-use/share-private-game-server). Approve the share before launching the game. Tailscale is a separate install. Slipcrest never installs it or changes network settings.

Sharing a device may grant access to other services on that computer. Share only with someone you trust. You can [limit guest access](https://tailscale.com/kb/1084/sharing) to Slipcrest's UDP port 42963 with Tailscale access rules and revoke the share after playing. Do not forward the port. Direct LAN packets are unencrypted. Tailscale encrypts its link.

## Start a ride

1. Install the **same release** on both machines. Choose each person's own **Rider 1** vehicle and tune it in the Workshop.
2. On the host, select the drop zone, weather and dune seed. Pick **Ride with friend → Create ride** and use left or right to select LAN or the host's Tailscale address. A saved private starting line falls back to Launch Valley.
3. Send the four groups of digits privately. On the other machine choose **Ride with friend → Join with code**. Type the digits or use the D-pad to change a digit and move left or right. Press A or Enter.
4. On the host, confirm the expected rider with A. The blue compass shows their bearing relative to your vehicle and distance in feet or miles. Either player can choose **Pause → Leave ride** to return both to their garages.

The code contains the host's private IPv4 address and a random six-digit PIN. It expires after five minutes without a join request. It works only on a network that already connects the machines. If the join times out, verify the selected network, allow Slipcrest on that private network if prompted, then create a fresh ride.

## What syncs

This mode supports two-player free riding. Each machine simulates its own steering, throttle and jumps locally. Both receive the other vehicle's pose and tire contacts, including slides and wheelspin. Local sand responds to those tracks. Ruts can differ slightly with network delay or missed packets. The machines can pass through one another.

The session uses fresh sand. Leaving restores each player's offline world, settings and records. Pausing stops your own vehicle. Local split screen remains available for collisions, towing, events, replays and persistent shared terrain.
