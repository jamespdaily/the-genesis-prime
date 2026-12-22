"""Runs a command once this machine has room for another test run.

    python3.13 -I scripts/workflow/test_place.py COMMAND [ARGS...]

The test runs of every worktree share one Postgres and one machine. A run first takes one of
GENESIS_TEST_PLACES places (1 unless set), each an flock on a file under
~/.genesis-prime/locks, then waits until the one-minute load is under GENESIS_TEST_LOAD_LIMIT
(6 unless set). The command inherits the lock, so when this process is killed the place stays taken
until the whole run has ended; when the command ends by itself this process unlocks the place, so a
daemon the command leaves behind cannot hold it. A signal that stops this process stops the command's
whole process group. After GENESIS_TEST_WAIT_SECONDS (1800 unless set) without room it stops with
status 75 and the command has not run. The status is otherwise the command's own.
"""

import fcntl
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

NO_ROOM = 75
POLL_SECONDS = 1.0


def setting(name: str, default: float) -> float:
    return float(os.environ.get(name) or default)


def take_place(folder: Path, places: int) -> int | None:
    """The descriptor that holds a free place, or None when every place is taken."""
    for number in range(1, places + 1):
        descriptor = os.open(folder / f"test-place-{number}", os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return descriptor
        except BlockingIOError:
            os.close(descriptor)
    return None


def wait_for(room, reason, deadline: float):
    """What `room` returns once it is not None; prints `reason` once, and exits at the deadline."""
    told = False
    while (found := room()) is None:
        if time.monotonic() >= deadline:
            print(f"run_tests: {reason()}; no room in time, NOTHING WAS RUN", file=sys.stderr)
            sys.exit(NO_ROOM)
        if not told:
            print(f"run_tests: {reason()}", file=sys.stderr, flush=True)
            told = True
        time.sleep(POLL_SECONDS)
    return found


def main() -> int:
    folder = Path.home() / ".genesis-prime" / "locks"
    folder.mkdir(parents=True, exist_ok=True)
    places = int(setting("GENESIS_TEST_PLACES", 1))
    limit = setting("GENESIS_TEST_LOAD_LIMIT", 6)
    deadline = time.monotonic() + setting("GENESIS_TEST_WAIT_SECONDS", 1800)
    place = wait_for(
        lambda: take_place(folder, places),
        lambda: f"waiting for another test run to end ({places} at once)",
        deadline,
    )
    wait_for(
        lambda: True if os.getloadavg()[0] < limit else None,
        lambda: f"waiting for the load, {os.getloadavg()[0]:.1f}, to fall under {limit:g}",
        deadline,
    )
    command = subprocess.Popen(sys.argv[1:], pass_fds=(place,), start_new_session=True)
    for stop in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        # The command may have inherited an ignored interrupt or hang-up, so it always gets SIGTERM.
        signal.signal(stop, lambda *_: os.killpg(command.pid, signal.SIGTERM))
    status = command.wait()
    if status < 0:
        # Stopped by a signal: what is left of the group keeps the lock until it has ended too.
        return 128 - status
    fcntl.flock(place, fcntl.LOCK_UN)
    return status


if __name__ == "__main__":
    sys.exit(main())
