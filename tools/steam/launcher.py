"""Controller-driven SteamOS updates. Only the parent launcher may activate a build.

The game gets a private directory for progress, two commands and a startup
receipt. A worker fetches a fixed GitHub release asset and tests it separately.
The only request to restart is an explicit game exit code after saving.
"""
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time

RELEASES = "https://github.com/GriffinBoris/slipcrest/releases"
ARCHIVE = "Slipcrest-SteamOS-x86_64.tar.gz"
GAME = "Slipcrest.x86_64"
ROOT = Path.home() / ".local/share/gitops/slipcrest"
ART = {"landscape": "", "portrait": "p", "hero": "_hero", "logo": "_logo"}
MIB = 1024 * 1024
MAX_SIZE = 768 * MIB
RESTART = 42
SEMVER = r"(?:0|[1-9][0-9]{0,4})"
BUILD = re.compile(rf"{SEMVER}\.{SEMVER}\.{SEMVER}")
MANAGED = re.compile(BUILD.pattern + "-[0-9a-f]{12}(?:[.]repair)?")


def version(text):
    if not isinstance(text, str) or not BUILD.fullmatch(text):
        raise ValueError("Invalid release number")
    return tuple(map(int, text.split(".")))


def metadata(data):
    """Manifest fields are data only. Never accept a URL, path or command."""
    if not isinstance(data, dict) or data.get("format") != 1:
        raise ValueError("Unsupported manifest")
    version(data.get("version"))
    size, digest, notes = data.get("bytes"), data.get("sha256"), data.get("notes")
    if type(size) is not int or not 0 < size <= MAX_SIZE:
        raise ValueError("Invalid archive size")
    if not isinstance(digest, str) or not re.fullmatch("[0-9a-f]{64}", digest):
        raise ValueError("Invalid digest")
    if not isinstance(notes, list) or not 1 <= len(notes) <= 3 or not all(
        isinstance(line, str) and line.isprintable() and 0 < len(line) <= 72 for line in notes
    ):
        raise ValueError("Supply one to three short notes")
    return {key: data[key] for key in ("format", "version", "bytes", "sha256", "notes")}


def manifest(archive, number, digest, notes):
    return metadata(dict(format=1, version=number, bytes=archive.stat().st_size,
                         sha256=digest, notes=notes.read_text().strip().splitlines()))


def write(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data))
    tmp.replace(path)


def state(work, phase, **extra):
    write(work / "state.json", dict(phase=phase, **extra))


def fetch(url, dest, size, seconds):
    subprocess.run([
        "curl", "-q", "--fail", "--location", "--silent", "--show-error",
        "--proto", "=https", "--proto-redir", "=https", "--max-redirs", "5",
        "--connect-timeout", "6", "--max-time", str(seconds),
        "--retry", "2", "--retry-delay", "1", "--retry-max-time", "7",
        "--max-filesize", str(size), "--output", str(dest), url,
    ], check=True, timeout=seconds + 8, stderr=subprocess.DEVNULL)
    if dest.stat().st_size > size:
        raise ValueError("Oversized download")


def check(work, installed):
    file = work / "release.json"
    fetch(f"{RELEASES}/latest/download/update.json", file, 16384, 12)
    info = metadata(json.loads(file.read_bytes()))
    if version(info["version"]) <= version(installed):
        state(work, "current")
    else:
        state(work, "available", **info)


def extract(archive, stage, number):
    """Only unpack ordinary files. Limit both expanded bytes and entry count."""
    total = 0
    with tarfile.open(archive, "r|gz") as tar:
        for count, entry in enumerate(tar):
            name = PurePosixPath(entry.name)
            if (count > 512 or not name.parts or name.is_absolute() or ".." in name.parts
                    or entry.size < 0 or not (entry.isfile() or entry.isdir())):
                raise ValueError("Unexpected archive entry")
            total += entry.size
            if total > MAX_SIZE:
                raise ValueError("Oversized build")
            dst = stage / name
            if entry.isdir():
                dst.mkdir(parents=True, exist_ok=True)
                continue
            dst.parent.mkdir(parents=True, exist_ok=True)
            with tar.extractfile(entry) as src, dst.open("xb") as out:
                shutil.copyfileobj(src, out, MIB)
    if (stage / "VERSION").read_text().strip() != number:
        raise ValueError("Archive version mismatch")
    for path in (GAME, "play.sh", "steam/launcher.py", "steam/shortcut-id.py",
                 *(f"art/{key}.png" for key in [*ART, "icon"])):
        if not (stage / path).is_file() or not (stage / path).stat().st_size:
            raise ValueError("Incomplete build")
    for path in (GAME, "play.sh"):
        (stage / path).chmod(0o755)
    compile((stage / "steam/launcher.py").read_bytes(), "launcher.py", "exec")


def probe_environment():
    # Steam injects both overlay architectures. The loader reports the
    # 32-bit overlay as an ERROR even on a healthy 64-bit build. Only the
    # headless probe should run without the overlay.
    env = os.environ.copy()
    preloads = re.split(r"[:\s]+", env.pop("LD_PRELOAD", ""))
    keep = [lib for lib in preloads if lib and Path(lib).name != "gameoverlayrenderer.so"]
    if keep:
        env["LD_PRELOAD"] = ":".join(keep)
    return env


def download(work, installed):
    info = metadata(json.loads((work / "release.json").read_bytes()))
    number = info["version"]
    if version(number) <= version(installed):
        raise ValueError("Not an upgrade")
    archive, stage = work / "archive", work / "stage"
    if shutil.disk_usage(work).free < info["bytes"] + MAX_SIZE + 64 * MIB:
        state(work, "space")
        return
    state(work, "downloading", **info)
    fetch(f"{RELEASES}/download/v{number}/{ARCHIVE}", archive, info["bytes"], 900)
    state(work, "verifying", **info)
    sha = hashlib.sha256()
    with archive.open("rb") as stream:
        for chunk in iter(lambda: stream.read(MIB), b""):
            sha.update(chunk)
    if archive.stat().st_size != info["bytes"] or sha.hexdigest() != info["sha256"]:
        raise ValueError("Archive digest mismatch")
    stage.mkdir()
    extract(archive, stage, number)
    archive.unlink()
    with (work / "verify.log").open("wb") as log:
        subprocess.run([str(stage / GAME), "--headless", "--audio-driver", "Dummy", "--quit-after", "360", "--", "--verify"],
                       cwd=stage, env=probe_environment(), stdout=log, stderr=subprocess.STDOUT,
                       timeout=120, check=True)
    log = (work / "verify.log").read_bytes()
    if b"SLIPCREST READY" not in log or b"ERROR:" in log:
        raise ValueError("Self-test failed")
    state(work, "ready", **info)


def worker(work, action, installed):
    try:
        if action == "check":
            check(work, installed)
        else:
            download(work, installed)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        # Distinguish an unavailable feed from a broken game executable.
        reason = "network" if exc.cmd[0] == "curl" else "probe"
        print("Slipcrest update error", reason, result(exc), file=sys.stderr)
        state(work, "offline" if action == "check" else "failed", reason=reason)
    except Exception as exc:
        reason = "archive" if isinstance(exc, (ValueError, tarfile.TarError)) else "storage"
        if str(exc) == "Self-test failed":
            reason = "probe"
        print("Slipcrest update error", reason, result(exc), file=sys.stderr)
        state(work, "failed", reason=reason)


def result(exc):
    if isinstance(exc, subprocess.CalledProcessError):
        return f"(exit {exc.returncode})"
    if isinstance(exc, subprocess.TimeoutExpired):
        return "(timed out)"
    return type(exc).__name__


def shortcut(build, config):
    entry = Path.home() / ".local/share/applications/slipcrest.desktop"
    return subprocess.check_output(
        [sys.executable, "-I", str(build / "steam/shortcut-id.py"), str(config / "shortcuts.vdf"),
         str(entry), str(ROOT / "launch")], timeout=10, text=True, stderr=subprocess.DEVNULL,
    ).strip()


def steam_profile(build):
    userdata = Path.home() / ".steam/steam/userdata"
    file = ROOT / "steam-profile"
    if file.exists():
        profile = file.read_text().strip()
        if not re.fullmatch(r"[0-9]+ [0-9]+", profile):
            raise ValueError("Invalid Steam profile")
        account, app_id = profile.split()
        config = userdata / account / "config"
        if shortcut(build, config) != app_id:
            raise ValueError("Steam shortcut changed")
        return config, app_id

    # Early installers activated the build before recording its account.
    # Recover only if exactly one account has this managed shortcut.
    matches = []
    for vdf in userdata.glob("*/config/shortcuts.vdf"):
        account = vdf.parent.parent.name
        if not re.fullmatch("[0-9]+", account):
            continue
        try:
            app_id = shortcut(build, vdf.parent)
        except subprocess.CalledProcessError:
            continue
        if re.fullmatch("[0-9]+", app_id):
            matches.append((vdf.parent, app_id))
    if len(matches) != 1:
        raise ValueError("Reinstall with the Steam account selected")
    config, app_id = matches[0]
    tmp = ROOT / ".profile-new"
    tmp.write_text(f"{config.parent.name} {app_id}\n")
    tmp.replace(file)
    return config, app_id


def artwork(build):
    config, app_id = steam_profile(build)
    paths = {name: config / "grid" / f"{app_id}{suffix}.png" for name, suffix in ART.items()}
    paths["icon"] = ROOT / "icon.png"
    for name, dst in paths.items():
        dst.parent.mkdir(parents=True, exist_ok=True)
        tmp = dst.with_suffix(".slipcrest-tmp")
        tmp.unlink(missing_ok=True)
        shutil.copyfile(build / "art" / f"{name}.png", tmp)
        tmp.replace(dst)


def managed(path):
    return (path.parent == ROOT / "versions" and MANAGED.fullmatch(path.name)
            and not path.is_symlink() and path.is_dir()
            and all((path / entry).is_file() for entry in (GAME, "VERSION", "play.sh", "art/icon.png")))


def activate(build, previous):
    # The live symlink is the last write. A crash before it leaves the old
    # executable intact. Only remove the exact managed build we replaced.
    try:
        artwork(build)
        link = ROOT / ".switch"
        link.unlink(missing_ok=True)
        link.symlink_to(build)
        link.replace(ROOT / "current")
    except Exception:
        with contextlib.suppress(Exception):
            artwork(previous)
        raise
    if managed(previous):
        shutil.rmtree(previous, ignore_errors=True)


def stop(child, group=False):
    if child is None or child.poll() is not None:
        return
    with contextlib.suppress(ProcessLookupError):
        if group:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except PermissionError:
                # A worker can exit between poll and killpg. Darwin can
                # report EPERM for a group whose last process is exiting.
                # Only accept this if our own child actually terminated.
                try:
                    child.wait(timeout=1)
                except subprocess.TimeoutExpired as exc:
                    raise PermissionError("Could not stop update worker") from exc
                return
        else:
            child.terminate()
    try:
        child.wait(timeout=4)
    except subprocess.TimeoutExpired:
        child.kill()
        child.wait()


def start(build, work, args):
    env = dict(os.environ, SLIPCREST_UPDATE_DIR=str(work))
    return subprocess.Popen([str(build / GAME), "--fullscreen", *args], cwd=build, env=env)


def trial(previous, work, info, args, timeout=90):
    """Do not switch current until the new game has drawn its garage."""
    name = f"{info['version']}-{info['sha256'][:12]}"
    target = ROOT / "versions" / name
    game = None
    moved = False
    try:
        if target.exists() or target.is_symlink():
            # An interrupted trial can leave exactly this verified version
            # on disk. Never run a cached copy in place of the new download.
            if target == previous or not managed(target):
                raise ValueError("Invalid target")
            target.rename(work / "interrupted")
        (work / "stage").rename(target)
        moved = True
        (work / "booted").unlink(missing_ok=True)
        state(work, "starting")
        game = start(target, work, args)
        deadline = time.monotonic() + timeout
        while game.poll() is None and time.monotonic() < deadline:
            receipt = work / "booted"
            if receipt.is_file() and receipt.read_text() == info["version"]:
                activate(target, previous)
                return game, target
            time.sleep(.1)
        raise ValueError("No startup receipt")
    except BaseException:
        stop(game)
        if moved and (ROOT / "current").resolve() != target:
            shutil.rmtree(target, ignore_errors=True)
        raise


def launch(work, args):
    build = (ROOT / "current").resolve(strict=True)
    installed = (build / "VERSION").read_text().strip()
    version(installed)
    task = None
    game = start(build, work, args)
    action = "check"
    try:
        while True:
            if game.poll() is not None:
                if game.returncode != RESTART:
                    return game.returncode
                if task:
                    task.wait(timeout=5)
                    task = None
                info = json.loads((work / "state.json").read_bytes())
                if info.get("phase") != "ready":
                    return 1
                info = metadata(info)
                try:
                    game, build = trial(build, work, info, args)
                except Exception as exc:
                    print("Slipcrest kept the previous version. Check Steam and retry.", result(exc), file=sys.stderr)
                    state(work, "rollback", **info)
                    game = start(build, work, args)
                else:
                    installed = info["version"]
                    state(work, "updated")
            if task and task.poll() is not None:
                if task.returncode:
                    state(work, "failed")
                task = None
            cmd = work / "command"
            if cmd.is_file():
                action = cmd.read_text()
            if action:
                stop(task, group=True)
                task = None
                shutil.rmtree(work / "stage", ignore_errors=True)
                (work / "archive").unlink(missing_ok=True)
                if action in ("check", "download"):
                    state(work, "checking" if action == "check" else "preparing")
                    task = subprocess.Popen([sys.executable, "-I", str(build / "steam/launcher.py"),
                                             "--worker", action, str(work), installed],
                                            start_new_session=True)
                # Acknowledge only after publishing the new state. Otherwise
                # the game can read a previous "current" response and start
                # a ride while a new mandatory check is still in flight.
                cmd.unlink(missing_ok=True)
                action = ""
            time.sleep(.08)
    finally:
        stop(task, group=True)
        stop(game)


def main(args):
    # Only invoked by the managed Steam shortcut. Verification is run
    # directly by the shell so it cannot recurse or take the install lock.
    with (ROOT / ".install.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("Slipcrest is already open or updating.", file=sys.stderr)
            return 1
        for old in ROOT.glob(".session-*"):
            if old.is_dir() and not old.is_symlink() and (old / ".owned").is_file():
                shutil.rmtree(old, ignore_errors=True)
        with tempfile.TemporaryDirectory(dir=ROOT, prefix=".session-") as folder:
            work = Path(folder)
            (work / ".owned").touch()
            return launch(work, args)


if __name__ == "__main__":
    try:
        if len(sys.argv) == 5 and sys.argv[1] == "--worker":
            worker(Path(sys.argv[3]), sys.argv[2], sys.argv[4])
        else:
            signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
            sys.exit(main(sys.argv[1:]))
    except Exception as exc:
        print("Slipcrest could not start. Check storage and reinstall.", result(exc), file=sys.stderr)
        sys.exit(1)
