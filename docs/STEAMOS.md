# Slipcrest on SteamOS

## Install or update

Switch to **Desktop Mode**, open Steam, sign in and exit Slipcrest. Open **Konsole** as your normal user and paste both lines together.

```bash
curl -fL --retry 3 https://github.com/GriffinBoris/slipcrest/releases/latest/download/install-steamos.sh -o "$HOME/install-slipcrest.sh" &&
bash "$HOME/install-slipcrest.sh"
```

The first line downloads the installer from the latest stable GitHub release. You can inspect it before running the second line. It downloads the exact matching archive, checks its SHA-256 digest and runs a game self-test. No sudo, Git, Proton or Godot install is needed.

Find **Slipcrest** in **Library → Non-Steam**. Choose a regular Gamepad layout for each controller in Steam Input. Return to Gaming Mode or restart Steam if a running library still has old artwork cached.

- **Updating** — Run both lines again. The installer reuses the shortcut, verifies all four grid images and the icon, then removes older managed game builds only after the new launcher passes. It leaves your saves alone.
- **Several Steam accounts** — Use the numeric folder name for the account signed in to Steam, for example `bash "$HOME/install-slipcrest.sh" 12345678`. The installer lists available userdata folders if you omit the number.
- **Existing manual shortcut** — If you already added Slipcrest yourself, remove that shortcut in Steam before using the managed installer. Your game data lives elsewhere.
- **Manual install or other Linux desktops** — Extract the [x86-64 Linux archive](https://github.com/GriffinBoris/slipcrest/releases/latest), run `./play.sh` or add `Slipcrest.x86_64` as a non-Steam game with the `--fullscreen` launch option. Leave compatibility tools off. A Vulkan-capable GPU is required. All five images are under `art/`.

## Ride together

On one machine, select **Screen → Side by side** or **Top & bottom**. Rider 1 starts the ride with A and Rider 2 joins with A on another controller. For two machines, update both copies and open **Ride with friend**. Share the eight-digit Internet code and compare the match number before accepting. See the [friend ride guide](FRIENDS.md) for details. In free ride, open **Pause** to change machines without leaving the world.

## Where the files go

The launcher is `~/.local/share/gitops/slipcrest/launch`. The symlink `current` in the same folder points at the active build. Steam registers the desktop entry with its SteamOS helper. The installer reads the assigned shortcut ID and leaves the shortcut database under Steam's control. Saves are under `~/.local/share/godot/app_userdata/Slipcrest/`. Back up both `riders.cfg` and `riders-tracks/` while the game is closed.

The checksum protects against incomplete or mismatched archives. Download the installer only from this project’s release page. It runs as your user.
