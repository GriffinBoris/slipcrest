# Slipcrest on SteamOS

## Update in Gaming Mode

Once both machines have the managed SteamOS install of **0.19.0 or newer**, each rider can update from their own controller.

1. Launch **Slipcrest** from **Library → Non-Steam**. The garage checks GitHub for a stable release. To check manually, start on **Start ride**, press **D-pad up twice**, then **A** on **Updates**.
2. Review the new version, download size and changes. Press **A** to download. Press **B** to skip or cancel. You can always ride offline.
3. Wait for the test to finish. Press **A** on **Restart & Play** to save and reopen Slipcrest. Press **A** to continue after it opens. Steam stays open. Use **B** to postpone the restart until later in the same session. Exiting the game discards an unapplied download.
4. Before starting a friend ride, compare the installed versions in **Updates**. Keyboard players can use the arrow keys, Enter and Esc.

If a check fails, choose **Try Again** or return to the garage. An interrupted download leaves the current game installed. If the new game fails to start, the launcher reopens the previous build. Once the new garage opens successfully, the launcher refreshes your artwork and removes the replaced build. Your game data lives outside both builds.

## One-time setup

Versions through 0.18.2 lack the updater. Run the installer below once for each older copy or a new machine. Keep Steam signed in and Slipcrest closed. If you already have SSH access to that SteamOS user, you can run the same two lines **in the SSH session** while the machine stays in Gaming Mode.

Otherwise switch to **Desktop Mode**, open **Konsole** as your normal user and paste both lines together.

```bash
curl -fL --retry 3 https://github.com/GriffinBoris/slipcrest/releases/latest/download/install-steamos.sh -o "$HOME/install-slipcrest.sh" &&
bash "$HOME/install-slipcrest.sh"
```

The first line downloads the installer from the latest stable GitHub release. You can inspect it before running the second line. It downloads the exact matching archive, checks its SHA-256 digest and runs a game self-test. No sudo, Git, Proton or Godot install is needed.

Find **Slipcrest** in **Library → Non-Steam**. Choose a regular Gamepad layout for each controller in Steam Input. Return to Gaming Mode or restart Steam if a running library still has old artwork cached.

- **Repair or upgrade from an older build** — Download and run the latest installer again. The installer reuses the shortcut, verifies all four grid images and the icon, then removes older managed game builds only after the new launcher passes. It leaves your saves alone.
- **Several Steam accounts** — Use the numeric folder name for the account signed in to Steam, for example `bash "$HOME/install-slipcrest.sh" 12345678`. The installer lists available userdata folders if you omit the number.
- **Existing manual shortcut** — If you already added Slipcrest yourself, remove that shortcut in Steam before using the managed installer. Your game data lives elsewhere.
- **Manual install or other Linux desktops** — Extract the [x86-64 Linux archive](https://github.com/GriffinBoris/slipcrest/releases/latest), run `./play.sh` or add `Slipcrest.x86_64` as a non-Steam game with the `--fullscreen` launch option. Leave compatibility tools off. A Vulkan-capable GPU is required. All five images are under `art/`. The in-game updater requires the managed SteamOS shortcut.

## Ride together

On one machine, select **Screen → Side by side** or **Top & bottom**. Rider 1 starts the ride with A and Rider 2 joins with A on another controller. For multiple machines, update each copy and open **Play Online**. Select **Create ride** and share the four digits from your ride menu. Friends select **Join with code**. You can also create or browse public rides. See the [friend ride guide](FRIENDS.md) for details. In free ride, open **Pause** to change machines without leaving the world.

## Where the files go

The launcher is `~/.local/share/gitops/slipcrest/launch`. The symlink `current` in the same folder points at the active build. Steam registers the desktop entry with its SteamOS helper. The installer reads the assigned shortcut ID and leaves the shortcut database under Steam's control. Saves are under `~/.local/share/godot/app_userdata/Slipcrest/`. Back up both `riders.cfg` and `riders-tracks/` while the game is closed.

The checksum protects against incomplete or mismatched archives. Download the installer only from this project’s release page. It runs as your user.
