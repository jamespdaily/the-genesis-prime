"""Runs a command once this machine has room for another test run.

    python3.13 -I scripts/workflow/test_place.py COMMAND [ARGS...]

The test runs of every worktree share one Postgres and one machine. A run first takes one of
GENESIS_TEST_PLACES places (4 unless set), each an flock on a file under ~/.genesis-prime/locks, then waits
until at least GENESIS_TEST_FREE_FLOOR percent of the machine's memory is free (40 unless set, a guess: four
runs left 66% free, and 40% without the cap below, so four runs may start on one reading). The command's
Erlang VMs get GENESIS_TEST_CORES schedulers (3 unless set, a quarter of the cores of the machine it was set
on), the compiler's included, because one uncapped run compiles on all of them; the ERL_FLAGS the caller set
come after it, so its own +S wins (a load measurement sets one). The load average is not asked: four runs
exceed any limit that means something, and it falls so slowly that runs waited on an idle machine. Places go
first come, first served: a waiting run holds a ticket, a numbered file there that is locked while the run
waits, and takes no place while a lower ticket is locked. Without the line, whichever run looked first got
the place, and one six-file run waited 75 minutes. The command inherits the lock, so when this process is
killed the place stays taken until the whole run has ended; when the command ends by itself this process
unlocks the place, so a daemon the command leaves behind cannot hold it. A signal that stops this process
stops the command's whole process group. After GENESIS_TEST_WAIT_SECONDS (1800 unless set) without room it
stops with status 75 and the command has not run. The status is otherwise the command's own.
"""

import contextlib
import fcntl
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

NO_ROOM = 75
POLL_SECONDS = 1.0
TICKET = "test-ticket-"


def setting(name: str, default: float) -> float:
    return float(os.environ.get(name) or default)


def free_percent() -> int:
    """How much of the machine's memory a new run can have, in percent."""
    if sys.platform == "darwin":
        level = ["/usr/sbin/sysctl", "-n", "kern.memorystatus_level"]
        return int(subprocess.run(level, capture_output=True, text=True, check=True).stdout)
    rows = dict(line.split(":", 1) for line in Path("/proc/meminfo").read_text().splitlines())
    return 100 * int(rows["MemAvailable"].split()[0]) // int(rows["MemTotal"].split()[0])


def lock_if_free(path: Path) -> int | None:
    """A descriptor that holds the file's lock, or None while another process holds it."""
    descriptor = os.open(path, os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return descriptor
    except BlockingIOError:
        os.close(descriptor)
        return None


@contextlib.contextmanager
def line_held(folder: Path):
    """Holds the line still: tickets are made, judged and removed only here, so none is seen before it is locked."""
    descriptor = os.open(folder / "test-line", os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX)
        yield
    finally:
        os.close(descriptor)


@contextlib.contextmanager
def ticket_in_line(folder: Path):
    """This run's ticket, behind every ticket already there, for the length of the with block."""
    with line_held(folder):
        # Numbered from the tickets there and not from the clock, which can be set back.
        last = max((int(other.name.removeprefix(TICKET)) for other in folder.glob(f"{TICKET}*")), default=0)
        ticket = folder / f"{TICKET}{last + 1:08d}"
        descriptor = lock_if_free(ticket)
    try:
        yield ticket
    finally:
        with line_held(folder):
            ticket.unlink(missing_ok=True)
        os.close(descriptor)


def is_first(folder: Path, ticket: Path) -> bool:
    """Whether no run that came earlier still waits; the ticket of a run that was killed is removed."""
    for older in sorted(folder.glob(f"{TICKET}*")):
        if older.name >= ticket.name:
            break
        abandoned = lock_if_free(older)
        if abandoned is None:
            return False
        older.unlink()
        os.close(abandoned)
    return True


def take_place(folder: Path, places: int, ticket: Path) -> int | None:
    """The descriptor that holds a free place, or None when it is not this run's turn or every place is taken."""
    with line_held(folder):
        if not is_first(folder, ticket):
            return None
        for number in range(1, places + 1):
            if (place := lock_if_free(folder / f"test-place-{number}")) is not None:
                return place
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
    places = int(setting("GENESIS_TEST_PLACES", 4))
    floor = setting("GENESIS_TEST_FREE_FLOOR", 40)
    cores = int(setting("GENESIS_TEST_CORES", 3))
    deadline = time.monotonic() + setting("GENESIS_TEST_WAIT_SECONDS", 1800)
    with ticket_in_line(folder) as ticket:
        place = wait_for(
            lambda: take_place(folder, places, ticket),
            lambda: f"waiting for another test run to end ({places} at once)",
            deadline,
        )
    wait_for(
        lambda: True if free_percent() >= floor else None,
        lambda: f"waiting for free memory, {free_percent()}%, to reach {floor:g}%",
        deadline,
    )
    flags = f"+S {cores}:{cores} {os.environ.get('ERL_FLAGS', '')}".strip()
    command = subprocess.Popen(
        sys.argv[1:], pass_fds=(place,), start_new_session=True, env={**os.environ, "ERL_FLAGS": flags}
    )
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
