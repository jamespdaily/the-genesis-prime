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
    columns = text.rstrip("\r\n").split("\t")
    if len(columns) != 6:
        raise NotAFrame("expected 6 tab-separated columns (folder, file, line, depth, id, body hex), got %d" % len(columns))
    folder, file, line, depth, message_id, body = columns
    try:
        number = int(message_id, 16) if message_id.lower().startswith("0x") else int(message_id)
        return Frame(folder, file, int(line), int(depth), number, bytes.fromhex(body))
    except ValueError as error:
        raise NotAFrame("%s: %s" % (text[:80], error)) from error


def collect(frames: Iterable[Frame]) -> dict[tuple[int, bytes], Seen]:
    """Each distinct (id, body) once, with how many frames hold it and the first of them; one pass, so what is kept grows
    with the distinct bodies, not with the frames."""
    seen: dict[tuple[int, bytes], Seen] = {}
    for position, each in enumerate(frames):
        found = seen.get((each.message_id, each.body))
        if found is None:
            seen[(each.message_id, each.body)] = Seen(each, position, 1)
        else:
            found.count += 1
    return seen


def verdict_of(result: dict) -> tuple[str, str]:
    """The verdict and its detail for what Oracle.check answered."""
    kind = result["result"]
    if kind == "REFUSED":
        text = "; ".join(result.get("client_text") or []) or "no text"
        return REFUSED, "%d of %d bits read; client: %s" % (result["bits_read"], result["total_bits"], text)
    if kind == "ACCEPTED with unread bits":
        return UNREAD, "%d of %d bits read, %d bits unread" % (result["bits_read"], result["total_bits"], result["unread_bits"])
    if kind == "ACCEPTED whole":
        return WHOLE, "%d of %d bits read" % (result["bits_read"], result["total_bits"])
    if kind == "not_registered":
        return (NETWORK_LAYER if result["id"] in NETWORK_IDS else NO_READER), result["why"]
    if kind == "no_reader":
        return NO_READER, result["why"]
    if kind == "fault":
        return NOT_JUDGED, result["why"]
    raise ValueError("the oracle answered %r" % (kind,))


def rows(seen: dict[tuple[int, bytes], Seen], check: Callable[[int, bytes], dict]) -> list[Row]:
    """One judgement per distinct (id, body); one row per (id, verdict), refused first, then by id."""
    grouped: dict[tuple[int, str], Row] = {}
    for (message_id, body), each in seen.items():
        verdict, detail = verdict_of(check(message_id, body))
        row = grouped.get((message_id, verdict))
        if row is None:
            grouped[(message_id, verdict)] = Row(message_id, verdict, detail, each.count, each.first, each.position)
        else:
            row.count += each.count
            if each.position < row.position:
                row.detail, row.first, row.position = detail, each.first, each.position
    return sorted(grouped.values(), key=lambda row: (ORDER.index(row.verdict), row.message_id))


def line_of(row: Row) -> str:
    first = row.first
    return "0x%04X  %s  %d frame%s  first %s %s line %d depth %d  %s" % (
        row.message_id, row.verdict, row.count, "" if row.count == 1 else "s",
        first.folder, first.file, first.line, first.depth, row.detail,
    )


def exit_code(found: list[Row]) -> int:
    return 0 if all(row.verdict in CLEAN for row in found) else 1


def lines_of(paths: list[str]) -> Iterable[str]:
    if not paths:
        yield from sys.stdin
    for path in paths:
        with open(path, encoding="utf-8") as handle:
            yield from handle


def main(argv: list[str]) -> int:
    started = time.monotonic()
    exe = os.environ.get("WILDSTAR_CLIENT_EXE")
    try:
        import client_oracle
        from client_pe import ClientPE
    except ImportError as error:
        print("frame_sweep: %s" % error, file=sys.stderr)
        return 2
    if client_oracle.unicorn is None or not exe:
        print("frame_sweep: run under $GENESIS_ORACLE_PYTHON (scripts/setup/oracle_venv.sh) with WILDSTAR_CLIENT_EXE set", file=sys.stderr)
        return 2
    try:
        total = 0

        def frames():
            nonlocal total
            for number, text in enumerate(lines_of(argv[1:]), 1):
                if text.strip():
                    try:
                        each = parse_frame(text)
                    except NotAFrame as error:
                        raise NotAFrame("input line %d: %s" % (number, error)) from error
                    total += 1
                    yield each

        seen = collect(frames())
        oracle = client_oracle.Oracle(ClientPE(Path(exe)))
    except (NotAFrame, OSError, ValueError, client_oracle.Fault) as error:
        print("frame_sweep: %s" % error, file=sys.stderr)
        return 2
    found = rows(seen, oracle.check)
    for row in found:
        print(line_of(row))
    print("frame_sweep: %d frames, %d distinct judged, %.1f seconds" % (total, len(seen), time.monotonic() - started), file=sys.stderr)
    return exit_code(found)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
