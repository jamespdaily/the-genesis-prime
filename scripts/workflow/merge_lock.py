"""Holds the merge worktree's lock for the whole life of a command.

    python3.13 -I scripts/workflow/merge_lock.py LOCKFILE LIMIT_SECONDS POLL_SECONDS -- COMMAND [ARGS...]

The lock is fcntl.flock on LOCKFILE, held by the open file descriptor that COMMAND inherits (this
process becomes COMMAND by exec). The operating system frees it when every holder of the descriptor
is gone, SIGKILL included, so there is no pid check and no take-over to race. While another run
holds it, this waits, naming the holder (its pid is written in the file) once per holder, and stops
with exit 1 naming the holder after LIMIT_SECONDS.
"""

import fcntl
import os
import sys
import time


def holder_of(path: str) -> str:
    try:
        with open(path) as file:
            return file.read().strip() or "unknown"
    except OSError:
        return "unknown"


def main() -> None:
    path, limit, poll = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
    command = sys.argv[sys.argv.index("--") + 1:]
    descriptor = os.open(path, os.O_RDWR | os.O_CREAT, 0o644)
    deadline = time.monotonic() + limit
    told = None
    while True:
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            holder = holder_of(path)
            if holder != told:
                print(f"merge_when_green: waiting for another run (pid {holder}) to leave the merge worktree",
                      file=sys.stderr, flush=True)
                told = holder
            if time.monotonic() >= deadline:
                print(f"merge_when_green: the merge worktree is still held by pid {holder} after {limit:g} s; "
                      "nothing was merged", file=sys.stderr)
                sys.exit(1)
            time.sleep(poll)
    os.ftruncate(descriptor, 0)
    os.write(descriptor, f"{os.getpid()}\n".encode())
    os.set_inheritable(descriptor, True)
    os.execvp(command[0], command)


main()
