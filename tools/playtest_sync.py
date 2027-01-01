"""Poll origin/main and refresh an isolated Godot playtest on macOS and Windows."""

import argparse
import os
from pathlib import Path
import queue
import signal
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import zipfile


REPO = Path(__file__).resolve().parents[1]
BRANCH = "refs/heads/main"
TRACKING_REF = "refs/remotes/origin/main"
STEAM_GAME = Path("steamapps") / "common" / "Godot Engine"


def find_godot(explicit):
    if explicit:
        path = Path(explicit).expanduser().resolve()
        if path.is_file():
            return path
        raise ValueError(f"Godot not found: {path}")

    candidates = []
    for name in ("godot4", "godot"):
        path = shutil.which(name)
        if path:
            candidates.append(Path(path))
    if sys.platform == "darwin":
        steam = Path.home() / "Library" / "Application Support" / "Steam"
        candidates.extend([
            steam / STEAM_GAME / "Godot.app" / "Contents" / "MacOS" / "Godot",
            Path("/Applications/Godot.app/Contents/MacOS/Godot"),
            Path.home() / "Applications/Godot.app/Contents/MacOS/Godot",
        ])
    elif os.name == "nt":
        steam = Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Steam"
        directory = steam / STEAM_GAME
        candidates.append(directory / "godot.exe")
        candidates.extend(p for p in sorted(directory.glob("Godot*.exe")) if "console" not in p.name.lower())
    return next((path.resolve() for path in candidates if path.is_file()), None)


class Playtest:
    def __init__(self, root, godot):
        self.root = root
        self.godot = godot
        self.revision = None
        self.snapshot = None
        self.game = None

    def git(self, *args):
        result = subprocess.run(
            ["git", "-C", str(REPO), *args], stdin=subprocess.DEVNULL,
            capture_output=True, text=True, errors="replace", timeout=60,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
        )
        if result.returncode:
            raise RuntimeError(result.stderr.strip() or f"git {args[0]} failed")
        return result.stdout.strip()

    def refresh(self):
        self.git("fetch", "--no-tags", "origin", f"+{BRANCH}:{TRACKING_REF}")
        revision = self.git("rev-parse", "--verify", f"{TRACKING_REF}^{{commit}}")
        if revision == self.revision:
            return

        candidate = Path(tempfile.mkdtemp(prefix=revision[:8] + "-", dir=self.root))
        project = candidate / "project"
        archive = candidate / "snapshot.zip"
        try:
            self.git("archive", "--format=zip", f"--output={archive}", revision)
            with zipfile.ZipFile(archive) as source:
                source.extractall(project)
            archive.unlink()
            if not (project / "project.godot").is_file():
                raise RuntimeError("origin/main has no project.godot")

            old = self.game if self.is_running() else None
            if old is not None:
                self.prepare(project)
                # The window may have been closed while assets were importing.
                if old.poll() is None:
                    self.stop()
                    self.launch(project)
                    print(f"Restarted game on {revision[:8]}.", flush=True)
        except BaseException:
            shutil.rmtree(candidate, ignore_errors=True)
            raise

        previous = self.snapshot
        self.revision, self.snapshot = revision, candidate
        if previous is not None:
            shutil.rmtree(previous, ignore_errors=True)
        print(f"Playtest ready: {revision[:8]}.", flush=True)

    def is_running(self):
        if self.game is not None and self.game.poll() is not None:
            self.game = None
        return self.game is not None

    def prepare(self, project):
        if self.godot is None:
            raise RuntimeError("Godot not found; restart this script with --godot <executable>.")
        marker = project / ".godot" / "playtest-sync-ready"
        if not marker.is_file():
            subprocess.run(
                [str(self.godot), "--headless", "--path", str(project), "--import"],
                cwd=project, stdin=subprocess.DEVNULL, check=True, timeout=300,
            )
            marker.touch()

    def launch(self, project):
        options = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == "nt" else {"start_new_session": True}
        self.game = subprocess.Popen(
            [str(self.godot), "--path", str(project)], cwd=project,
            stdin=subprocess.DEVNULL, **options,
        )

    def play(self):
        if self.is_running():
            return
        if self.snapshot is None:
            self.refresh()
        project = self.snapshot / "project"
        self.prepare(project)
        self.launch(project)
        print(f"Started game on {self.revision[:8]}.", flush=True)

    def stop(self):
        if self.is_running():
            self.game.terminate()
            try:
                self.game.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.game.kill()
                self.game.wait()
        self.game = None


def read_commands(commands):
    for line in sys.stdin:
        commands.put(line.strip().lower())
    commands.put("quit")


def watch(playtest, interval, service=False):
    commands = queue.Queue()
    play_requested = False
    if service:
        def request_play(_signal, _frame):
            nonlocal play_requested
            play_requested = True

        def stop_service(_signal, _frame):
            raise KeyboardInterrupt

        signal.signal(signal.SIGUSR1, request_play)
        signal.signal(signal.SIGTERM, stop_service)
        print("Watching origin/main as a background service.", flush=True)
    else:
        print("Watching origin/main. Enter or play: launch; stop: close game; quit: exit.", flush=True)
        threading.Thread(target=read_commands, args=(commands,), daemon=True).start()
    next_check = 0.0
    last_error = None
    while True:
        if time.monotonic() >= next_check:
            try:
                playtest.refresh()
                last_error = None
            except (OSError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
                if str(exc) != last_error:
                    print(f"Sync failed; will retry: {exc}", file=sys.stderr, flush=True)
                    last_error = str(exc)
            next_check = time.monotonic() + interval
        wait = max(0.0, next_check - time.monotonic())
        if service:
            if not play_requested:
                time.sleep(min(wait, 0.25))
                continue
            play_requested = False
            command = "play"
        else:
            try:
                command = commands.get(timeout=wait)
            except queue.Empty:
                continue
        try:
            if command in ("", "play"):
                playtest.play()
            elif command == "stop":
                playtest.stop()
            elif command == "quit":
                return
            else:
                print("Commands: play, stop, quit.", flush=True)
        except (OSError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
            print(exc, file=sys.stderr, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="path to the Godot executable")
    parser.add_argument("--interval", type=int, default=10, help="poll interval in seconds (default: 10)")
    parser.add_argument("--service", action="store_true", help="macOS background mode; SIGUSR1 opens the game")
    args = parser.parse_args()
    if args.interval < 1:
        parser.error("--interval must be at least one second")
    if args.service and sys.platform != "darwin":
        parser.error("--service is only supported on macOS")
    try:
        godot = find_godot(args.godot)
    except ValueError as exc:
        parser.error(str(exc))

    with tempfile.TemporaryDirectory(prefix="draftgame-playtest-") as temp:
        playtest = Playtest(Path(temp), godot)
        try:
            watch(playtest, args.interval, args.service)
        except KeyboardInterrupt:
            pass
        finally:
            playtest.stop()


if __name__ == "__main__":
    main()
