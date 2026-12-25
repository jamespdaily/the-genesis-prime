"""Compares every message of schema.toml with what the client's own reader or writer does, and drafts the rows of a
message the schema does not hold. client_oracle.py's machine runs the client; this file watches its bit stream.

Use: WILDSTAR_CLIENT_EXE names the client; run under the oracle venv's python ($GENESIS_ORACLE_PYTHON):
    $GENESIS_ORACLE_PYTHON -I message_layout.py check [--schema PATH] [ID...]
    $GENESIS_ORACLE_PYTHON -I message_layout.py draft ID

check compares field order, widths, counted parts and total size. A message the client receives (server_to_client) is
checked against its reader: a body is built from the schema (arrays of no entries, then of 2, more where a message holds a
second count field; each union variant; every other number 1, so that a count or flag the schema misses makes the client read on) and every read is compared. A message the
client sends is checked against its writer: the writer runs on a zeroed record, then with single bytes of the record set
to 1 or to a union's kind, with address 0 mapped so that a null array or text pointer reads as zeros; every run's output
must read back under the schema, and every array, whole frame and union variant must be written by some run. Each byte is
also set to every kind the union's bits hold and the schema has no variant for: a kind the writer then writes is a
difference, and nothing else of those runs is judged. `both` is checked both ways. It prints a line for each message that
differs (DIFFERS), that the machine could not run (FAULT) or that the search could not compare (NOT COMPARED), then a
summary. Exit 1 for a DIFFERS or a FAULT, 2 for a missing client, venv or schema or an unknown id.

Bytes the client moves as one block carry no field edges: each field in them must start and end on a byte, but whole bytes
moved between neighbours, two fields merged into one and a field split at a byte are not seen.

draft prints the rows of one message as the client reads it, else as it writes it: widths, order, texts and counted
parts. Where a number picks the layout (a union item's kind), it drafts that of 0 and says where 1 differs. It does not
give names, meanings or when to send; each name is left as an open question.
"""

import argparse
import dataclasses
import os
import struct
import sys
import time
import tomllib
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import client_oracle  # noqa: E402
from client_oracle import unicorn  # noqa: E402
from client_pe import ClientPE  # noqa: E402

SCHEMA = Path(__file__).resolve().parents[4] / "src/genesis_prime/data/message/schema.toml"
# A call of one of these is one event, however often it moves the position; each is a fact record of the same address.
# Every other move of the position is an event of its own: the readers and writers often do a plain value inline.
READERS = {0x140336A40: "text", 0x140337160: "block"}
WRITERS = {0x140336040: "text", 0x140335FB0: "narrow_text", 0x1403360D0: "block", 0x1403365E0: "frame"}
# This tool's own layout of a writer's run, in the machine's heap above the oracle's record space.
RECORD, OUTPUT, OUTPUT_SIZE = client_oracle.HEAP + 0x100000, client_oracle.HEAP + 0x200000, 0x100000
NULL_SIZE = 0x10000  # address 0 and up, mapped for a writer: a null pointer reads zeros
PADDING = 16  # bytes of zeros after a built body
WRITE_CAP = 300_000  # this tool's guess: the longest write of a zeroed record takes far fewer instructions
ENTRY_LIMIT = 4096  # more entries than this from a poked count is not a run worth reading
NESTING = 3  # how deep a draft looks for counted parts inside entries; this tool's guess


@dataclasses.dataclass(frozen=True)
class Event:
    """One stretch of the stream the client read or wrote: where it starts, its bits, and which function moved it."""

    start: int
    width: int
    kind: str


class Watch:
    """Records the events of a machine. A read or write of a value stores the stream's pointer and then its bit offset,
    so each store of the offset ends an event. Where the width is a multiple of 8 the client may store the pointer
    alone: such a store ends an event when the next one, or the end, shows no offset followed it. A call of a grouping
    function is one event, from a hook at its entry and at its return address."""

    def __init__(self, machine, functions, pointer, offset, base):
        self.machine, self.pointer, self.offset, self.base = machine, pointer, offset, base
        self.returns = set()
        self.clear()
        for address, stored in ((pointer, self._pointer_stored), (offset, self._offset_stored)):
            machine.uc.hook_add(unicorn.UC_HOOK_MEM_WRITE, stored, begin=address, end=address)
        for address, kind in functions.items():
            machine.uc.hook_add(unicorn.UC_HOOK_CODE, self._enter, kind, begin=address, end=address)

    def clear(self):
        self.events, self.open, self.end, self.moved = [], None, 0, None

    def position(self, pointer=None, offset=None):
        pointer = self.machine.u64(self.pointer) if pointer is None else pointer
        offset = self.machine.u64(self.offset) if offset is None else offset
        return (pointer - self.base) * 8 + offset

    def _add(self, end, kind):
        if end > self.end:
            self.events.append(Event(self.end, end - self.end, kind))
            self.end = end

    def _settle(self):
        """A pointer stored with no offset after it: the offset it goes with is the one still there."""
        if self.moved is not None:
            moved, self.moved = self.moved, None
            self._add(self.position(pointer=moved), "bits")

    def _pointer_stored(self, uc, access, address, size, value, _user):
        if not self.open:
            self._settle()
            self.moved = value

    def _offset_stored(self, uc, access, address, size, value, _user):
        if not self.open:
            self.moved = None
            self._add(self.position(offset=value), "bits")

    def _enter(self, uc, address, size, kind):
        if self.open:
            return
        self._settle()
        rsp = self.machine.reg("RSP")
        back = self.machine.u64(rsp)
        self.open = (kind, back, rsp + 8)
        if back not in self.returns:
            self.returns.add(back)
            uc.hook_add(unicorn.UC_HOOK_CODE, self._leave, begin=back, end=back)
            uc.ctl_remove_cache(back, back + 1)

    def _leave(self, uc, address, size, _user):
        if not self.open or address != self.open[1] or self.machine.reg("RSP") != self.open[2]:
            return
        kind, self.open = self.open[0], None
        self._add(self.position(), kind)

    def finish(self):
        """The events, with any bits that moved unseen kept as an event no field matches."""
        self._settle()
        # a function the client jumps to as its last step returns past the run's end, so its hook never fires
        self._add(self.position(), self.open[0] if self.open else "untracked")
        return self.events


class Reading:
    """The client's readers: the oracle's own check, watched."""

    def __init__(self, image):
        self.oracle = client_oracle.Oracle(image)
        stream = client_oracle.STREAM
        self.watch = Watch(self.oracle.machine, READERS, stream + 0x18, stream + 0x20, client_oracle.BUFFER)

    def run(self, message_id, body):
        """The oracle's answer and the events for the body followed by zeros: with 64 bits left the readers take their
        one-step path, and a reader that reads on past the body shows it."""
        self.watch.clear()
        answer = self.oracle.check(message_id, body + bytes(PADDING))
        if answer["result"] == "fault":
            raise client_oracle.Fault(answer["why"])
        return answer, self.watch.finish()


@dataclasses.dataclass
class Written:
    hresult: int
    events: list
    output: int  # the stream as one number, its first bit lowest
    reads: frozenset  # the addresses the writer read from the record and from address 0


class Writing:
    """The client's writers, on a record of zeros with the given bytes set."""

    def __init__(self, image):
        self.oracle = client_oracle.Oracle(image)
        m = self.oracle.machine
        m.uc.mem_map(0, NULL_SIZE)
        m.snapshot()
        self.watch = Watch(m, WRITERS, client_oracle.CHUNK + 0x20, client_oracle.STREAM + 0x10, OUTPUT)
        self.reads = set()
        for begin, end in ((0, NULL_SIZE - 1), (RECORD, RECORD + 0xFFFF)):
            m.uc.hook_add(unicorn.UC_HOOK_MEM_READ, self._read, begin=begin, end=end)

    def _read(self, uc, access, address, size, value, user):
        self.reads.add(address)

    def run(self, message_id, pokes, cap=WRITE_CAP):
        row, m = self.oracle.table[message_id], self.oracle.machine
        m.restore()
        m.write(client_oracle.CHUNK, struct.pack("<QQQQQ", 0, 0, OUTPUT, OUTPUT + OUTPUT_SIZE, OUTPUT))
        m.write(client_oracle.STREAM, struct.pack("<QQQQQQ", 0, client_oracle.CHUNK, 0, 0, 0, 0))
        for address, value in pokes.items():
            m.write(address, bytes([value]))
        self.reads.clear()
        self.watch.clear()
        hresult = m.call(row.writer, client_oracle.STREAM, RECORD, cap=cap) & 0xFFFFFFFF
        events = self.watch.finish()
        output = int.from_bytes(m.read(OUTPUT, (self.watch.position() + 7) // 8), "little")
        return Written(hresult, events, output, frozenset(self.reads))


class Differs(Exception):
    """The client and the schema disagree at a field."""


class UnknownKind(Differs):
    """The client writes a union item of a kind the schema has no variant for."""


class Unfollowable(Exception):
    """What the tool cannot follow, so it says nothing about the schema: a count too large to read, or a whole frame in a
    body to build."""


@dataclasses.dataclass
class Schema:
    messages: list
    records: dict
    unions: dict


def load_schema(path):
    data = tomllib.loads(Path(path).read_text(encoding="utf-8"))
    return Schema(
        data["message"],
        {r["name"]: r for r in data.get("record", [])},
        {u["name"]: u for u in data.get("union", [])},
    )


def walk(schema, fields, take, variant, where="", covered=None):
    """Goes through fields in wire order. take(path, kind, width, role, field) accounts for one field and answers its
    value; role is "count" for a number that counts entries, "units" for a counted text's, else the field's kind.
    variant(union, path) picks a union item's variant. Counted parts and variants met are added to covered."""
    values = {}
    counting = {f["count_field"] for f in fields if "count_field" in f}

    def part(spec, label):
        """One entry of an array, or a record or union standing as a field."""
        if spec in schema.unions:
            chosen = variant(schema.unions[spec], label)
            if covered is not None:
                covered.add((spec, chosen["tag"]))
            spec = chosen["record"]
        walk(schema, schema.records[spec]["fields"], take, variant, label + ".", covered)

    def single(f, path, name):
        """One field, or one entry of an array."""
        kind = f["kind"]
        if kind in ("unsigned", "unsigned_below", "constant"):
            values[name] = take(path, "bits", f["bits"], "count" if name in counting else kind, f)
        elif kind == "float32":
            take(path, "bits", 32, kind, f)
        elif kind == "half_float_at_least":
            take(path, "bits", 16, kind, f)
        elif kind == "guid":
            # a word, two halves and 8 bytes: record 0x1400a8780
            for part_name, width in (("first", 32), ("second", 16), ("third", 16)):
                take(path + "." + part_name, "bits", width, kind, f)
            take(path + ".last", "blob", 64, kind, f)
        elif kind == "endpoint":
            take(path + ".address", "bits", 32, "unsigned", {})
            take(path + ".port", "bits", 16, "unsigned", {})
        elif kind == "raw_bytes":
            take(path, "blob", 8 * f["count"], kind, f)
        elif kind in ("wide_text", "wide_units"):
            take(path, "text", None, kind, f)
        elif kind in ("counted_wide_text", "counted_wide_text_without_terminator"):
            units = take(path + " (count)", "bits", 16, "units", f)
            if units:
                take(path, "blob", 16 * units, kind, f)
        elif kind == "whole_frame":
            take(path, "frame", None, kind, f)
        elif kind == "record":
            part(f["record"], path)
        elif kind == "array":
            source = f.get("counted_by") or f.get("count_field")
            n = values[source] if source else take(path + " (count)", "bits", f["count_bits"], "count", f)
            values[name] = n
            if n > ENTRY_LIMIT:
                raise Unfollowable("the zeroed record's write counts %d entries at %s" % (n, path))
            if n and covered is not None:
                covered.add(id(f))
            element = f["element"]
            if element in schema.records or element in schema.unions:
                entry = {"kind": "record", "record": element}
            else:
                entry = {"kind": element, "bits": f.get("element_bits")}
            for i in range(n):
                label = "%s[%d]" % (path, i)
                single(entry, label, label)
        else:
            raise ValueError("%s: the tool does not know the kind %r" % (path, kind))

    for f in fields:
        single(f, where + f["name"], f["name"])


def reached(schema, fields, seen=None):
    """Every field that fields reach, those of their records and unions included, each record once."""
    seen = set() if seen is None else seen
    for f in fields:
        yield f
        spec = f.get("record") or f.get("element")
        if spec in schema.unions:
            records = [v["record"] for v in schema.unions[spec]["variants"]]
        else:
            records = [spec] if spec in schema.records else []
        for record in records:
            if record not in seen:
                seen.add(record)
                yield from reached(schema, schema.records[record]["fields"], seen)


def unions_of(schema, fields):
    """The unions that fields reach."""
    names = {f.get("record") or f.get("element") for f in reached(schema, fields)}
    return [union for name, union in schema.unions.items() if name in names]


def parts_of(schema, fields):
    """Every array, whole frame and union variant a message can hold, as {key added to covered: name}: what some write
    must show."""
    kinds = {"array": "array", "whole_frame": "whole frame"}
    parts = {id(f): "%s %s" % (kinds[f["kind"]], f["name"]) for f in reached(schema, fields) if f["kind"] in kinds}
    for union in unions_of(schema, fields):
        parts.update({(union["name"], v["tag"]): "%s kind %d" % (union["name"], v["tag"]) for v in union["variants"]})
    return parts


class Events:
    """Takes a walk's fields from the client's events. A block of bytes may cover several fields, and a blob field (a
    GUID, raw bytes) may arrive in several events."""

    def __init__(self, events):
        self.events, self.index, self.used = events, 0, 0

    def next(self, path, expected):
        if self.index >= len(self.events):
            raise Differs("field %s: the schema has %s, the client's stream ends before it" % (path, expected))
        return self.events[self.index]

    def take(self, path, kind, width):
        """The stretch (start, bits) the client used for one field."""
        if kind == "frame" and self.index == len(self.events):
            return 0, 0  # an inner frame of no bytes, from a pointer with none behind it
        expected = "a text" if kind == "text" else "a whole frame" if kind == "frame" else "%d bits" % width
        event = self.next(path, expected)
        start = event.start + self.used
        if kind in ("text", "frame"):
            if event.kind != kind or self.used or (width is not None and event.width != width):
                raise self.differs(path, expected, event)
            self.index += 1
            return start, event.width
        left = width
        while left:
            event = self.next(path, expected)
            rest = event.width - self.used
            whole = not self.used and left == width == rest
            inside = kind == "blob" and not self.used and rest <= left  # the event lies wholly within this field
            holds = left == width and left <= rest  # the field lies wholly within this event
            aligned = not (self.used % 8 or width % 8)  # a block is bytes: its fields start and end on one
            if not (event.kind == "block" and aligned and (holds or inside) or event.kind == "bits" and (inside or whole)):
                raise self.differs(path, expected, event)
            step = min(left, rest)
            left -= step
            self.used += step
            if self.used == event.width:
                self.index, self.used = self.index + 1, 0
        return start, width

    def differs(self, path, expected, event):
        what = {"bits": "%d bits", "block": "a block of %d bits", "text": "a text of %d bits",
                "narrow_text": "a narrow text of %d bits", "frame": "a whole frame of %d bits",
                "untracked": "%d bits outside its readers and writers"}[event.kind] % event.width
        return Differs("field %s: the schema has %s, the client has %s" % (path, expected, what))

    def done(self):
        if self.index < len(self.events):
            rest = sum(e.width for e in self.events[self.index:]) - self.used
            raise Differs("after the last field: the client has %d bits more than the schema" % rest)


def bits(value, width):
    return value & ((1 << width) - 1)


def built_value(role, field, entries, turn):
    """The number a built body holds in a field: the entry count, a kind the schema names, else 1."""
    if role == "count":
        return entries
    if role == "units":
        return entries + (field["kind"] == "counted_wide_text")
    if role == "constant":
        return field["value"]
    if role in ("float32", "half_float_at_least"):
        return 0x3F800000 if role == "float32" else 0x3C00  # 1.0 in each
    if "values" in field:
        return field["values"][turn % len(field["values"])]["value"]
    return min(1, field.get("limit", 2) - 1)


def built_body(schema, fields, entries, turn):
    """A body of the schema's own shape, and the fields in it, as (path, kind, width): arrays of `entries` entries, or
    none, union variants and named values taken in turn from the turn-th. Each count that stands apart from its entries
    (count_field) says one entry more than the one before, so that two the schema exchanges build different bodies."""
    value, size, plan, turns, counts = 0, 0, [], {}, {}

    def variant(union, _path):
        nth = turns.get(union["name"], turn)
        turns[union["name"]] = nth + 1
        return union["variants"][nth % len(union["variants"])]

    def take(path, kind, width, role, field):
        nonlocal value, size
        answer = None
        if kind == "frame":
            raise Unfollowable("field %s: the tool builds no whole frame for a reader to take" % path)
        if kind == "text":
            # WriteWideText's short form (record 0x140336040): a 0 bit, the count in 7 bits, 16 bits for each unit
            raw = entries << 1 | sum(ord("a") << (8 + 16 * i) for i in range(entries))
            width = 8 + 16 * entries
        elif kind == "blob":
            raw = int.from_bytes(b"\x01" * (width // 8), "little")
        else:
            apart = role == "count" and "count_bits" not in field  # an inline count is its array's own row
            more = counts.setdefault(id(field), len(counts)) if apart and entries else 0
            raw = answer = built_value(role, field, entries + more, turn)
        plan.append((path, kind, width))
        value |= bits(raw, width) << size
        size += width
        return answer

    walk(schema, fields, take, variant)
    return value.to_bytes((size + 7) // 8, "little"), plan


def check_reader(schema, message, reading):
    """Raises Differs where the client's reader does not read a built body as the schema lays it out."""
    message_id, fields = message["id"], message["fields"]
    turns = max([len(u["variants"]) for u in unions_of(schema, fields)]
                + [len(f["values"]) for f in reached(schema, fields) if "values" in f] + [1])
    for entries, turn in [(0, 0)] + [(2, k) for k in range(turns)]:
        body, plan = built_body(schema, fields, entries, turn)
        answer, events = reading.run(message_id, body)
        stream = Events(events)
        for path, kind, width in plan:
            stream.take(path, kind, width)
        stream.done()
        if answer["result"] == "REFUSED":
            raise Differs("the client's reader answers REFUSED to a body of the schema's shape: %s"
                          % ("; ".join(answer.get("client_text") or []) or "no text"))


def read_back(schema, message, written):
    """The counted parts and variants one write shows, when its whole output reads under the schema."""
    stream, covered = Events(written.events), set()

    def take(path, kind, width, role, field):
        start, width = stream.take(path, kind, width)
        if kind == "frame" and width:
            covered.add(id(field))
        return bits(written.output >> start, width)

    def variant(union, path):
        event = stream.next(path, "a union item")
        tag = bits(written.output >> (event.start + stream.used), union["tag_bits"])
        for v in union["variants"]:
            if v["tag"] == tag:
                return v
        raise UnknownKind("field %s: the client writes kind %d, which the union %s has no variant for"
                          % (path, tag, union["name"]))

    walk(schema, message["fields"], take, variant, covered=covered)
    stream.done()
    return covered


def check_writer(schema, message, writing):
    """Raises Differs where a write of the client does not read under the schema; returns the counted parts and
    variants no write showed."""
    message_id = message["id"]
    parts = parts_of(schema, message["fields"])
    wanted = set(parts)
    base = writing.run(message_id, {}, cap=client_oracle.INSTRUCTION_CAP)
    if base.hresult & 0x80000000:
        raise client_oracle.Fault("the writer fails on a zeroed record with 0x%08x" % base.hresult)
    shown = read_back(schema, message, base)
    seen = set(shown)
    unions = unions_of(schema, message["fields"])
    unnamed = {tag for union in unions
               for tag in set(range(1 << union["tag_bits"])) - {v["tag"] for v in union["variants"]}}
    unprobed = {union["name"] for union in unions}  # no run searched so far holds an item of these
    queue = [({}, base, shown)]
    for pokes, written, shown in queue:  # grows as a run shows a new part
        if pokes and not wanted - seen and not unprobed:
            break
        unprobed -= {key[0] for key in shown if isinstance(key, tuple)}
        values = {1} | {key[1] for key in wanted - seen if isinstance(key, tuple) and key[1]}
        for address in sorted(written.reads - set(pokes)):
            for value in sorted(values | unnamed):
                poked = {**pokes, address: value}
                try:
                    run = writing.run(message_id, poked)
                    if run.hresult & 0x80000000:
                        continue
                    covered = read_back(schema, message, run)
                except (client_oracle.Fault, Unfollowable):
                    continue  # a poked byte made a count or a pointer the run cannot follow
                except UnknownKind:
                    raise
                except Differs:
                    if value in values:
                        raise
                    continue  # tried only as a kind: in a count it writes entries the count's bits cannot say
                if covered - seen:
                    seen |= covered
                    queue.append((poked, run, covered))
    return sorted(parts[key] for key in wanted - seen)


def compare(schema, message, reading, writing):
    """One message's verdict: (None, "") when the client agrees, else the word of its line and why."""
    message_id, direction = message["id"], message["direction"]
    row = reading.oracle.table.get(message_id)
    if row is None:
        return "DIFFERS", "the client registers no message of this id"
    try:
        if direction in ("server_to_client", "both"):
            if not row.reader:
                return "DIFFERS", "the client has no reader for a message the schema says it receives"
            check_reader(schema, message, reading)
        if direction in ("client_to_server", "both"):
            if not row.writer:
                return "DIFFERS", "the client has no writer for a message the schema says it sends"
            missing = check_writer(schema, message, writing)
            if missing:
                return "NOT COMPARED", "no write of the search shows %s" % ", ".join(missing)
    except Differs as difference:
        return "DIFFERS", str(difference)
    except Unfollowable as why:
        return "NOT COMPARED", str(why)
    except client_oracle.Fault as fault:
        return "FAULT", str(fault)
    return None, ""


def check(image, schema, ids):
    started = time.monotonic()
    reading, writing = Reading(image), Writing(image)
    chosen = [m for m in schema.messages if not ids or m["id"] in ids]
    found = {"DIFFERS": 0, "FAULT": 0, "NOT COMPARED": 0}
    for message in chosen:
        word, why = compare(schema, message, reading, writing)
        if word:
            found[word] += 1
            print("%s 0x%04X %s (%s): %s" % (word, message["id"], message["name"], message["direction"], why))
    print("message_layout: %d messages, %d differ, %d faulted, %d not compared, %.1f seconds"
          % (len(chosen), found["DIFFERS"], found["FAULT"], found["NOT COMPARED"], time.monotonic() - started))
    return 1 if found["DIFFERS"] or found["FAULT"] else 0


# Drafting: what one more of a number, or one set byte of a record, adds to the stream.


def shapes(events):
    return [(e.width, e.kind) for e in events]


def inserted(base, longer):
    """Where `longer` holds more than `base`: (index in base, the added shapes), or None."""
    a, b = shapes(base), shapes(longer)
    if len(b) <= len(a):
        return None
    head = 0
    while head < len(a) and a[head] == b[head]:
        head += 1
    added = len(b) - len(a)
    return (head, b[head:head + added]) if b[head + added:] == a[head:] else None


def doubled(entry):
    """What two entries add where one adds `entry`: a block of bytes grows, other fields repeat."""
    if len(entry) == 1 and entry[0][1] == "block":
        return [(2 * entry[0][0], "block")]
    return entry * 2


def counted(base, one_run, two_run):
    """What setting a number to 1 and to 2 does to the events: ("count", at, arrays) when two doubles what one adds (a
    second array may follow the first, counted by the same number); ("switch", at, [added]) when it adds but does not
    double; ("change", at, []) when the layout differs from `at` with nothing simply added; else None."""
    one, two = inserted(base, one_run), inserted(base, two_run)
    if one is None:
        a, b = shapes(base), shapes(one_run)
        if a == b:
            return None
        return "change", next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b))), []
    at, entry = one
    for cut in range(len(entry), 0, -1):
        first, rest = entry[:cut], entry[cut:]
        if two == (at, doubled(first) + doubled(rest)):
            return "count", at, [first, rest] if rest else [first]
    return "switch", at, [entry]


class ReaderProbe:
    """A message's events as the client reads a body of zeros with some numbers set."""

    def __init__(self, reading, message_id):
        self.reading, self.message_id = reading, message_id

    def run(self, settings):
        body = 0
        for start, width, value in settings:
            body |= bits(value, width) << start
        return self.reading.run(self.message_id, body.to_bytes(4096, "little"))[1]

    def trials(self, settings, events, low, high):
        """(index of a number in events, the settings with it 1, the events then, what it counts)."""
        for index in range(low, high):
            event = events[index]
            if event.kind != "bits":
                continue
            tried = [settings + ((event.start, event.width, value),) for value in (1, 2)]
            one, two = (self.run(each) for each in tried)
            found = counted(events, one, two)
            if found:
                yield index, tried[0], one, found


class WriterProbe:
    """A message's events as the client writes a record of zeros with some bytes set."""

    def __init__(self, writing, message_id):
        self.writing, self.message_id = writing, message_id

    def run(self, settings):
        return self.writing.run(self.message_id, dict(settings), cap=client_oracle.INSTRUCTION_CAP)

    def trials(self, settings, events, low, high):
        base = self.run(settings)
        for address in sorted(base.reads - {a for a, _ in settings}):
            runs = []
            for value in (1, 2):
                try:
                    runs.append(self.run(settings + ((address, value),)))
                except client_oracle.Fault:
                    break
            if len(runs) < 2:
                continue
            # the number this byte is: the first that reads 0 on the zeroed record and 1 once the byte is 1
            index = next((i for i, e in enumerate(events[low:high], low) if e.kind == "bits"
                          and bits(base.output >> e.start, e.width) == 0
                          and bits(runs[0].output >> e.start, e.width) == 1), None)
            found = index is not None and counted(events, runs[0].events, runs[1].events)
            if found:
                yield index, settings + ((address, 1),), runs[0].events, found


def find_parts(probe, settings, events, low, high, depth=0):
    """The counted and switched parts of events[low:high]: (index of the number, kind, at, arrays, the events with one
    entry, the parts inside that entry)."""
    parts = []
    for index, one_settings, one, (kind, at, arrays) in probe.trials(settings, events, low, high):
        if any(part[0] == index for part in parts):
            continue
        inside = []
        if kind == "count" and depth < NESTING:
            inside = find_parts(probe, one_settings, one, at, at + sum(map(len, arrays)), depth + 1)
        parts.append((index, kind, at, arrays, one, inside))
    return parts


class Draft:
    def __init__(self, evidence):
        self.evidence, self.records = evidence, []

    def row(self, name, spec):
        return '  { name = "%s", %s, evidence = "%s", open = "What is %s?" },' % (name, spec, self.evidence, name)

    def plain(self, name, event):
        if event.kind == "text":
            return self.row(name, 'kind = "wide_text"')
        if event.kind == "block":
            return self.row(name, 'kind = "raw_bytes", count = %d' % (event.width // 8))
        if event.kind == "bits":
            return self.row(name, 'kind = "unsigned", bits = %d' % event.width)
        return "  # %s: %d bits of kind %s" % (name, event.width, event.kind)

    def element(self, events, low, high, parts, record):
        """How an array names its entry: a number's width, else a record of its own, which this adds."""
        shape = shapes(events[low:high])
        if len(shape) == 1 and shape[0][1] in ("bits", "block") and not parts:
            return 'element = "unsigned", element_bits = %d' % shape[0][0]
        rows = self.rows(events, low, high, parts, record + "_")
        self.records += ["", "[[record]]", 'name = "%s"' % record, "fields = ["] + rows + ["]"]
        return 'element = "%s"' % record

    def rows(self, events, low, high, parts, prefix):
        """The fields of events[low:high] in order, each counted part as an array after the number that counts it."""
        lines, names, number = [], {}, 0
        for position in range(low, high + 1):
            for index, kind, at, arrays, one, inside in parts:
                # a comment about a number follows its row, even where the layout changes at the number itself
                if position != (at if kind == "count" else max(at, index + 1)):
                    continue
                if kind == "change":
                    number_name = names[index][0]
                    since = "here" if at > index else "at or before %s" % number_name
                    lines.append("  # when %s is 1 the layout changes from %s, and only that of 0 is drafted"
                                 % (number_name, since))
                    continue
                if kind == "switch":
                    added = ", ".join("%d bits (%s)" % shape for shape in arrays[0])
                    lines.append("  # when %s is 1 the client adds: %s" % (names[index][0], added))
                    continue
                start, first = at, None
                for entry in arrays:
                    name, end = "field_%d" % (number + 1), start + len(entry)
                    element = self.element(one, start, end, [p for p in inside if start <= p[0] < end],
                                           "%s%d" % (prefix or "entry_", number + 1))
                    counter, line = names[index]
                    if len(arrays) == 1 and index == at - 1 and lines[-1] == line:
                        lines.pop()  # the count stands right before its entries, as the schema's own arrays have it
                        name, source = counter, "count_bits = %d" % events[index].width
                    else:
                        number += 1
                        source = 'counted_by = "%s"' % first if first else 'count_field = "%s"' % counter
                    lines.append(self.row(name, 'kind = "array", %s, %s' % (source, element)))
                    start, first = end, first or name
            if position < high:
                number += 1
                name = "field_%d" % number
                names[position] = (name, self.plain(name, events[position]))
                lines.append(names[position][1])
        return lines


def draft(image, message_id):
    reading = Reading(image)
    row = reading.oracle.table.get(message_id)
    if row is None:
        raise ValueError("the client registers no message 0x%04X" % message_id)
    if row.reader:
        probe, address, side = ReaderProbe(reading, message_id), row.reader, "reader"
        base = probe.run(())
    else:
        probe, address, side = WriterProbe(Writing(image), message_id), row.writer, "writer"
        base = probe.run(()).events
    parts = find_parts(probe, (), base, 0, len(base))
    sheet = Draft("0x%x" % address)
    rows = sheet.rows(base, 0, len(base), parts, "")
    head = "# message 0x%04X as the client's %s 0x%x lays it out: %d bits with every count 0" % (
        message_id, side, address, sum(e.width for e in base))
    return "\n".join([head, "fields = ["] + rows + ["]"] + sheet.records)


def number(text):
    return int(text, 0)


def main(argv):
    parser = argparse.ArgumentParser(prog="message_layout.py", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("check")
    one.add_argument("--schema", type=Path, default=SCHEMA)
    one.add_argument("id", type=number, nargs="*")
    two = commands.add_parser("draft")
    two.add_argument("id", type=number)
    args = parser.parse_args(argv[1:])
    exe = os.environ.get("WILDSTAR_CLIENT_EXE")
    if unicorn is None or not exe:
        print("message_layout: run under $GENESIS_ORACLE_PYTHON (scripts/setup/oracle_venv.sh) with WILDSTAR_CLIENT_EXE set",
              file=sys.stderr)
        return 2
    try:
        image = ClientPE(Path(exe))
        if args.command == "draft":
            try:
                print(draft(image, args.id))
            except Exception:
                print("message_layout: drafting message 0x%04X failed" % args.id, file=sys.stderr)
                raise
            return 0
        schema = load_schema(args.schema)
        unknown = set(args.id) - {m["id"] for m in schema.messages}
        if unknown:
            raise ValueError("not in the schema: %s" % ", ".join("0x%04X" % i for i in sorted(unknown)))
        return check(image, schema, set(args.id))
    except (OSError, ValueError, client_oracle.Fault) as error:
        print("message_layout: %s" % error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
