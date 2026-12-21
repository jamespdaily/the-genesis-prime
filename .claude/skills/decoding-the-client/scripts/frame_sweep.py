"""Says, for each server message id in a recording, whether the client's own reader accepts the bytes the server wrote.

Use: the frames come from the Gleam tool, the verdicts from client_oracle.py's machine, so the second half runs under the
oracle venv's python ($GENESIS_ORACLE_PYTHON, built by scripts/setup/oracle_venv.sh) with WILDSTAR_CLIENT_EXE set:

    gleam run -m tools/server_frames -- FOLDER... > frames.tsv
    $GENESIS_ORACLE_PYTHON -I frame_sweep.py frames.tsv        (no file: the lines are read from standard input)

Each input line is tab-separated: folder, file, line, depth, message id (as 0x0244 or in decimal), body in hex. Each
distinct (id, body) is judged once, by Oracle.check; one line is printed for each (id, verdict) with how many frames it
covers and where the first is:

    0x0191  REFUSED  3 frames  first FOLDER FILE line 12 depth 1  40 of 64 bits read; client: <what the client reported>

A verdict is one of
    REFUSED                    the reader failed (a negative HRESULT; the client logs it and skips the frame)
    ACCEPTED with unread bits  the reader finished with 8 or more bits of the body unread (the client does not log it)
    ACCEPTED whole             under 8 bits unread
    no reader                  the id is not registered, or registered with a writer only: the client cannot read it
    not judged                 the oracle faulted (an import with no stand-in, the instruction cap, a CPU error); a
                               fault says nothing about the bytes and is never counted accepted
    network layer              ids 0, 1 and 2: the client's own dispatcher handles them before any reader
                               (ReadMessageFrame 0x140331990; client_oracle.py's not_registered for them), so no
                               reader judges the body
The count and the summary line on standard error (frames, distinct bodies judged, seconds) are of frames, not of lines.

Exit 0 when every frame is ACCEPTED whole or of the network layer; 1 when any is REFUSED, accepted with unread bits, has no
reader or is not judged (this project's guess: a frame no one judged is not a clean sweep); 2 for a missing exe or venv or an
input line that is no frame. The verdict names, the line layout and the exit codes are this project's own guesses.
"""

import dataclasses
import os
import sys
import time
from pathlib import Path
from typing import Callable, Iterable

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

REFUSED = "REFUSED"
UNREAD = "ACCEPTED with unread bits"
WHOLE = "ACCEPTED whole"
NO_READER = "no reader"
NOT_JUDGED = "not judged"
NETWORK_LAYER = "network layer"
NETWORK_IDS = (0, 1, 2)  # RegisterMessage 0x1403309a0: "Besides the network layer's own ids 0, 1 and 2"
CLEAN = (WHOLE, NETWORK_LAYER)  # the verdicts that leave the exit code 0
ORDER = (REFUSED, UNREAD, NO_READER, NOT_JUDGED, WHOLE, NETWORK_LAYER)


@dataclasses.dataclass(frozen=True)
class Frame:
    folder: str
    file: str
    line: int
    depth: int
    message_id: int
    body: bytes


@dataclasses.dataclass
class Seen:
    """A distinct (id, body): how many frames hold it, and the first of them."""

    first: Frame
    position: int
    count: int


@dataclasses.dataclass
class Row:
    """The frames of one id that got one verdict."""

    message_id: int
    verdict: str
    detail: str
    count: int
    first: Frame
    position: int


class NotAFrame(ValueError):
    pass


def parse_frame(text: str) -> Frame:
    raise NotImplementedError("the stub: parse_frame")


def collect(frames: Iterable[Frame]) -> dict[tuple[int, bytes], Seen]:
    raise NotImplementedError("the stub: collect")


def verdict_of(result: dict) -> tuple[str, str]:
    raise NotImplementedError("the stub: verdict_of")


def rows(seen: dict[tuple[int, bytes], Seen], check: Callable[[int, bytes], dict]) -> list[Row]:
    raise NotImplementedError("the stub: rows")


def line_of(row: Row) -> str:
    raise NotImplementedError("the stub: line_of")


def exit_code(found: list[Row]) -> int:
    raise NotImplementedError("the stub: exit_code")


def main(argv: list[str]) -> int:
    raise NotImplementedError("the stub: main")


if __name__ == "__main__":
    sys.exit(main(sys.argv))
