"""Exercise the real launcher in disposable homes with a fake game and GitHub."""
import hashlib
import io
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock

LAUNCHER = Path(__file__).resolve().parents[1] / "tools/steam/launcher.py"
GAME = "Slipcrest.x86_64"
OLD = "0.19.0"
NEW = "0.20.0"

# Model both game processes. Require the old build until the first frame,
# and only allow it to retire after the new game acknowledges its version.
CLIENT = r'''#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path

case = os.environ["CASE"]
home = Path.home()
build = Path.cwd()
root = build.parent.parent
current = root / "current"
if "--verify" in sys.argv:
    (home / "tested").touch()
    if case == "probe" or "gameoverlayrenderer.so" in os.environ.get("LD_PRELOAD", ""):
        print("ERROR: probe failed")
    print("SLIPCREST READY")
    sys.exit()
if case == "success":
    assert "gameoverlayrenderer.so" in os.environ["LD_PRELOAD"]
work = Path(os.environ["SLIPCREST_UPDATE_DIR"])
def active():
    return (current / "VERSION").read_text().strip()

assert active() == "0.19.0"
assert "--fullscreen" in sys.argv
is_new = (build / "VERSION").read_text().strip() == "0.20.0"
if is_new:
    (home / "started").touch()
    if case == "crash":
        sys.exit(1)
    (work / "booted").write_text("0.20.0")
sent = False
for i in range(450):
    time.sleep(.02)
    if not (work / "state.json").exists():
        continue
    phase = json.loads((work / "state.json").read_text())["phase"]
    if phase == "available" and not sent and case != "later":
        (work / "command").write_text("download")
        sent = True
    elif phase == "downloading" and case == "quit":
        break
    elif phase == "ready":
        assert active() == "0.19.0"
        sys.exit(42)
    elif phase == "updated":
        assert is_new and active() == "0.20.0"
        break
    elif phase in ("failed", "rollback", "offline", "current") or (
            phase == "available" and case == "later"):
        assert not is_new and active() == "0.19.0"
        break
else:
    sys.exit("Update timed out")
(home / "result").write_text(phase)
'''

CURL = r'''#!/bin/sh
set -eu
while [ "$1" != --output ]; do shift; done
case "$3" in
https://github.com/GriffinBoris/slipcrest/releases/latest/download/update.json)
    [ "$CASE" != offline ] || exit 6
    cp "$HOME/manifest" "$2" ;;
https://github.com/GriffinBoris/slipcrest/releases/download/v0.20.0/Slipcrest-SteamOS-x86_64.tar.gz)
    if [ "$CASE" = quit ]; then sleep 6; fi
    cp "$HOME/build.tar.gz" "$2" ;;
*) exit 1 ;;
esac
'''


def executable(path, text):
    path.write_text(text)
    path.chmod(0o755)


class LauncherTest(unittest.TestCase):
    def scenario(self, case, expected):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder).resolve()
            root = home / ".local/share/gitops/slipcrest"
            old = root / "versions" / (OLD + "-aaaaaaaaaaaa")
            current = root / "current"
            fresh = home / "new"
            for build, number in ((old, OLD), (fresh, NEW)):
                (build / "steam").mkdir(parents=True)
                (build / "art").mkdir()
                (build / "VERSION").write_text(OLD if case == "version" else number)
                executable(build / GAME, CLIENT)
                executable(build / "play.sh", "#!/bin/sh\n")
                shutil.copyfile(LAUNCHER, build / "steam/launcher.py")
                app = 999 if case == "profile" and number == NEW else 123
                script = "import sys; sys.exit(sys.argv[1])" if case == "lookup" and number == NEW else f"print({app})"
                (build / "steam/shortcut-id.py").write_text(script)
                for label in ("landscape", "portrait", "hero", "logo", "icon"):
                    (build / "art" / (label + ".png")).write_text(number)
            current.symlink_to(old)
            if case in ("missing", "ambiguous"):
                for account in (["456"] if case == "missing" else ["456", "789"]):
                    config = home / ".steam/steam/userdata" / account / "config"
                    config.mkdir(parents=True)
                    (config / "shortcuts.vdf").touch()
            else:
                (root / "steam-profile").write_text("456 123")
            (root / "icon.png").write_text(OLD)
            save = home / ".local/share/godot/app_userdata/Slipcrest/riders.cfg"
            save.parent.mkdir(parents=True)
            save.write_text("Keep my ride")
            executable(home / "curl", CURL)
            archive = home / "build.tar.gz"
            with tarfile.open(archive, "w:gz") as tar:
                for path in sorted(fresh.iterdir()):
                    tar.add(path, arcname=path.name)
                if case == "escape":
                    info = tarfile.TarInfo("../outside")
                    info.size = 1
                    tar.addfile(info, io.BytesIO(b"x"))
                if case == "link":
                    info = tarfile.TarInfo("shortcut")
                    info.type, info.linkname = tarfile.SYMTYPE, str(save)
                    tar.addfile(info)
            digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            number = {"current": OLD, "older": "0.9.0", "malformed": "1/2"}.get(case, NEW)
            (home / "manifest").write_text(json.dumps(dict(
                format=1, version=number, notes=["Sample"], bytes=archive.stat().st_size,
                sha256="0"*64 if case == "digest" else digest)))
            env = dict(os.environ, HOME=str(home), CASE=case, PATH=f"{home}:" + os.environ["PATH"])
            if case == "success":
                env["LD_PRELOAD"] = "/steamrt64/gameoverlayrenderer.so:/steamrt32/gameoverlayrenderer.so"
            child = subprocess.run([sys.executable, "-I", str(current / "steam/launcher.py")],
                                   cwd=root, env=env, capture_output=True, text=True, timeout=20)
            self.assertEqual(child.returncode, 0, child.stderr)
            self.assertEqual((home / "result").read_text(), expected, child.stderr)
            self.assertEqual(save.read_text(), "Keep my ride")
            if case == "lookup":
                self.assertIn("exit 1", child.stderr)
                self.assertNotIn(str(home), child.stderr)
                self.assertNotIn("userdata", child.stderr)
            if case == "missing":
                self.assertEqual((root / "steam-profile").read_text().strip(), "456 123")
            if case == "ambiguous":
                self.assertFalse((root / "steam-profile").exists())
            self.assertEqual((home / "tested").exists(), expected in ("updated", "rollback") or case == "probe")
            self.assertEqual((home / "started").exists(), expected in ("updated", "rollback"))
            self.assertFalse(list(root.glob(".session-*")))
            self.assertEqual(len(list((root / "versions").iterdir())), 1)
            self.assertEqual((root / "icon.png").read_text(), NEW if expected == "updated" else OLD)
            if expected == "updated":
                self.assertFalse(old.exists())
                self.assertEqual(current.resolve().name, NEW + "-" + digest[:12])
                self.assertEqual((home / ".steam/steam/userdata/456/config/grid/123p.png").read_text(), NEW)
            else:
                self.assertEqual(current.resolve(), old)

    def test_download_retries_are_bounded(self):
        fetch = runpy.run_path(str(LAUNCHER))["fetch"]
        with tempfile.TemporaryDirectory() as tmp, mock.patch("subprocess.run") as run:
            output = Path(tmp) / "feed"
            output.write_bytes(b"ok")
            fetch("https://example.invalid", output, 32, 12)
            args = run.call_args.args[0]
            self.assertEqual(args[args.index("--retry") + 1], "2")
            self.assertLess(run.call_args.kwargs["timeout"], 24)

    def test_download_failure_reasons(self):
        worker = runpy.run_path(str(LAUNCHER))["worker"]
        for exc, reason in [(ValueError("Archive digest mismatch"), "archive"),
                            (subprocess.TimeoutExpired(["curl"], 20), "network"),
                            (subprocess.CalledProcessError(1, ["game"]), "probe")]:
            with mock.patch.dict(worker.__globals__, {"state": mock.Mock(),
                                                      "download": mock.Mock(side_effect=exc)}), \
                 mock.patch("sys.stderr"):
                worker(Path("."), "download", OLD)
                worker.__globals__["state"].assert_called_once_with(Path("."), "failed", reason=reason)

    def test_probe_preserves_other_preloads(self):
        probe_environment = runpy.run_path(str(LAUNCHER))["probe_environment"]
        with mock.patch.dict(os.environ, LD_PRELOAD="a.so /steamrt32/gameoverlayrenderer.so:b.so"):
            self.assertEqual(probe_environment()["LD_PRELOAD"], "a.so:b.so")
            self.assertIn("gameoverlayrenderer.so", os.environ["LD_PRELOAD"])

    def test_worker_exit_race(self):
        stop = runpy.run_path(str(LAUNCHER))["stop"]
        worker = mock.Mock(pid=123)
        worker.poll.return_value = None
        worker.wait.return_value = 0
        with mock.patch("os.killpg", side_effect=PermissionError):
            stop(worker, group=True)
            worker.wait.assert_called_once_with(timeout=1)
            worker.wait.side_effect = subprocess.TimeoutExpired("worker", 1)
            with self.assertRaises(PermissionError):
                stop(worker, group=True)

    def test_update(self):
        for case, expected in (
            ("success", "updated"), ("current", "current"), ("older", "current"),
            ("later", "available"), ("quit", "downloading"), ("offline", "offline"),
            ("malformed", "failed"), ("digest", "failed"), ("version", "failed"),
            ("escape", "failed"), ("link", "failed"), ("probe", "failed"),
            ("crash", "rollback"), ("profile", "rollback"), ("lookup", "rollback"),
            ("missing", "updated"), ("ambiguous", "rollback"),
        ):
            with self.subTest(case=case):
                self.scenario(case, expected)


if __name__ == "__main__":
    unittest.main()
