# Slipcrest on SteamOS

## Update in Gaming Mode

**Already on 0.19.0–0.23.0?** Each player needs to install 0.24.0 or newer once using the existing controller updater. Launch Slipcrest, select **Updates** from the garage with **↑ ↑ A** from **Start ride**, press **A** to download, then press **A** on **Restart & Play**. Older releases can still skip their own prompt.

**From 0.24.0 onward**, the game checks the latest stable release before you play. It checks again in the garage after 15 minutes. You can finish a ride in progress.

1. With a current build, the garage opens automatically. When **Update required** appears, review the notes and press **A** to download. **B** exits to Steam and discards any unfinished update.
2. After verification, press **A** on **Restart & Play**. The game saves, reopens and checks that the new garage starts. Press **A** to continue. Steam stays open.
3. If something goes wrong, select **Try Again**. The old installation stays in place until the new build starts, the launcher refreshes the artwork and the switch succeeds. A failed attempt still requires an update. The launcher then removes the replaced build after a successful switch.

Use **Enter** and **Esc** on a keyboard. For a manual check, open **Garage → Updates → Check Again**.

**Offline play.** When GitHub is unreachable and the game has no record of a newer build, press **B** for local play, including solo, split screen and LAN. Internet rides need a successful check. If the game has already found an update, relaunching offline still requires that update. Reconnect and retry.

## Reinstall Slipcrest

**Updating from 0.27.0 or earlier?** The old launcher can misread a Steam overlay warning as a failed game test. If you see **Update interrupted** after the download, use the installer below once. Version 0.27.1 runs the test without the overlay and keeps it available during rides.

1. Save and exit Slipcrest. Keep Steam open and signed in. Leave the managed Slipcrest shortcut in your library.
2. Use the two commands under [One-time setup](#one-time-setup). The installer checks the new build, reuses the existing shortcut and removes superseded managed builds. Your saves, controls and tracks stay in place.
3. Wait for **Installed Slipcrest**. Return to Gaming Mode and open **Library → Non-Steam → Slipcrest**. Check the version under **Garage → Updates**. Future updates can use the controller again.

**Repairing the same version** works with the same installer. It unpacks and tests a fresh copy, even when that version is already on disk. Leave the installed build in place so the installer can switch back if the launch test fails.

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
- **Several Steam accounts** — Use the numeric folder name for the account signed in to Steam, for example `bash "$HOME/install-slipcrest.sh" 12345678`. Find that number in Desktop Mode under `~/.steam/steam/userdata/`. If a controller update cannot identify the shortcut, reinstall with the account number.
- **Existing manual shortcut** — If you already added Slipcrest yourself, remove that shortcut in Steam before using the managed installer. Your game data lives elsewhere.
- **Manual install or other Linux desktops** — Extract the [x86-64 Linux archive](https://github.com/GriffinBoris/slipcrest/releases/latest), run `./play.sh` or add `Slipcrest.x86_64` as a non-Steam game with the `--fullscreen` launch option. Leave compatibility tools off. A Vulkan-capable GPU is required. All five images are under `art/`. Standalone Linux and Mac builds check the same feed. Choose **Open Release** to download the new build, then quit and replace the old copy. In-game installation requires the managed SteamOS shortcut.

## Ride together

On one machine, select **Multiplayer → Split screen → Layout → Side by side** or **Top & bottom**. Rider 1 starts the ride with A and Rider 2 joins with A on another controller. For multiple machines, update each copy and open **Multiplayer → Online free ride**. Select **Create ride** and share the four digits from your ride menu. Friends select **Join with code**. You can also create or browse public rides. See the [friend ride guide](FRIENDS.md) for details. In free ride, open **Pause** to change machines without leaving the world.

## Where the files go

The launcher is `~/.local/share/gitops/slipcrest/launch`. The symlink `current` in the same folder points at the active build. Steam registers the desktop entry with its SteamOS helper. The installer reads the assigned shortcut ID and leaves the shortcut database under Steam's control. Saves are under `~/.local/share/godot/app_userdata/Slipcrest/`. Close the game and back up that entire folder. Keep these files together.

- `riders.cfg` holds your profile and `controls.cfg` holds your bindings. A previous settings file ends in `.bak`. The game can restore a profile from that copy. It keeps an unreadable original beside the new profile with a `.broken` suffix.
- `riders-island/000000.sct` holds local tracks, time and marked starts. Keep other numbered island files until the game has saved an older ride to slot zero.
- `riders-island-camp.cfg` and `riders-island-camp-island/` hold your private camp. Restore both the settings and the numbered files from the same backup.
- `riders-tracks/` contains retired desert tracks. The island leaves them alone.

The checksum protects against incomplete or mismatched archives. Download the installer only from this project’s release page. It runs as your user.
