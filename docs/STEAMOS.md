# SteamOS installation

The native archive includes the executable, fullscreen launcher, credits and five library images. Use a regular Gamepad layout for each device. The controller that starts a ride is player one. The second player joins on a different device with A.

For a manual install, extract the archive into a permanent folder, add `Slipcrest.x86_64` as a non-Steam game and use `--fullscreen`. Leave Proton disabled. The `art` directory contains the portrait grid, landscape, hero, logo and icon.

## Managed installation

The optional installer in the game's repository follows the same desktop entry convention as the other locally managed games. It needs a signed-in SteamOS session. Use a private temporary directory on the machine, copy `tools/steam/install` and `tools/steam/shortcut-id.py` into it and put the archive there as `game.tar.gz`. From this directory supply the SHA-256 digest from the matching release and its numeric version.

```sh
bash install "$archive_sha256" "$version"
```

If there are multiple Steam accounts, append the relevant numeric userdata directory name. The installer checks the archive, extracts it into a versioned directory and runs the embedded verification before switching the launcher. It asks the SteamOS client to register the desktop entry. It reads the shortcut ID from the account's shortcuts file and verifies the four matching grid images. It leaves the binary shortcut file under Steam's control.

The launcher is `~/.local/share/gitops/slipcrest/launch`. The active build is a symlink named `current` in that directory. Each update reuses the registered shortcut. After the new launcher passes its check and the installed artwork matches the package, the installer removes superseded Slipcrest build directories. It skips other directories and symbolic links. The game stores settings and records outside the installation. Exit the game before updating.
