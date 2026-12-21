"""Runs one registered message reader of WildStar64.exe on given bytes, under the unicorn CPU emulator, and says
whether the client accepts them.

Use: WILDSTAR_CLIENT_EXE names the client; run under the oracle venv's python ($GENESIS_ORACLE_PYTHON, built by
scripts/setup/oracle_venv.sh), for example `$GENESIS_ORACLE_PYTHON -I client_oracle.py check 0xf1 e359d148acd207000000`.
    check <id> <hex>   one JSON line: "result" and the bit counts
    table              one JSON line per message the client registers: id, size, sizer, writer, reader, initialiser
"result" is REFUSED (a negative HRESULT; "client_text" holds what the client reported), "ACCEPTED whole" (under 8
bits unread), "ACCEPTED with unread bits" (8 or more), or not_registered, no_reader, fault (the tool could not
finish: an import with no stand-in, the instruction cap, a CPU error; a fault says nothing about the bytes).
Exit 2: the exe is missing or not a PE, or one of the client's own initialisers faults.
One machine is built per start (image, five stand-ins: a TEB, three imports that return a fixed value, and the end of
the stream's chain; the table the client's two initialisers and the network object's own registration register) and restored for each check. The names and the
JSON shape are this project's own guesses.
"""

import argparse
import ctypes
import dataclasses
import json
import os
import struct
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from client_pe import ClientPE  # noqa: E402

try:
    import unicorn
    from unicorn import x86_const as x86
except ImportError:
    unicorn = None

INSTRUCTION_CAP = 2_000_000  # this project's guess: no check of the 462 readers x 6 bodies reaches it
STACK, HEAP, DATA, SENTINEL, STUB, TEB = 0x10000000, 0x20000000, 0x30000000, 0x40000000, 0x50000000, 0x60000000
REGIONS = ((STACK, 0x200000), (HEAP, 0x400000), (DATA, 0x400000), (SENTINEL, 0x1000), (STUB, 0x10000), (TEB, 0x1000))
IMPORT_STUBS = STUB + 0x1000  # 16 bytes of stub address per import slot
# Stand-ins 2, 4 and 5, each import's fixed return value (1 is the TEB, 3 the chain node). The Tls pair is safe: on its
# error paths AllocateMessageSpace (fact record 0x1403374e0) stores TlsGetValue's result and writes it back with the
# second TlsSetValue, never reads TlsSetValue's, and only keeps the scope chain that ReportError (record 0x1401971e0)
# reads, so 0 for "no report in progress" changes no verdict.
STAND_IN_IMPORTS = {"kernel32.dll!OutputDebugStringA": 0, "kernel32.dll!TlsGetValue": 0, "kernel32.dll!TlsSetValue": 1}
INITIALISERS = (0x14006C290, 0x1400A8190)  # the only callers of Register besides the network object's own: 1,104 + 28 ids (fact record 0x1403309a0)
NETWORK_INITIALISER = 0x140333850  # RegisterNetworkMessages(unused, network object): ids 0, 1 and 2 (fact record 0x140333850)
NETWORK_GLOBAL, REGISTER = 0x140C65808, STUB + 0x100  # the initialisers read the network object here and call its slot 0
OBJECT, VTABLE = DATA + 0x1000, DATA + 0x2000
SIZE_LIMIT, ALLOCATE, REPORT_ERROR = 0x140335EC0, 0x1403374E0, 0x1401971E0  # fact records of the same addresses
SPACE_SCALE = 0x140B79F58  # float 2.0: the dispatcher sets a record space's limit to MessageSizeLimit * this (0x140331990)
TEXT_BIAS = 0x12FA640  # ReportError's message pointer is stored plus this (record 0x1401971e0)
STREAM_VTABLE = 0x140B64918  # the received stream, laid out as in ParseWrappedMessage 0x140331620's locals
CHUNK, STREAM, SPACE, NODE1, NODE2, BUFFER = (DATA + off for off in (0x3000, 0x3100, 0x3200, 0x3400, 0x3500, 0x10000))
ARENA = 0x100000  # the record space's capacity: this project's guess (the client's constructor 0x1403300b0 has no record)


def classify(hresult: int, bits_read: int, total_bits: int) -> dict:
    """The client's dispatcher fails a frame on a negative HRESULT (0x140331990, jns at 0x140331f3a) and does not skip
    unread bytes after a good one (the next frame starts there), so 8 or more unread bits is not a whole body."""
    if hresult & 0x80000000:
        return {"result": "REFUSED", "hresult": hresult, "bits_read": bits_read, "total_bits": total_bits}
    if bits_read > total_bits:
        raise ValueError("the reader took %d bits of a %d-bit body without failing" % (bits_read, total_bits))
    unread = total_bits - bits_read
    result = {"bits_read": bits_read, "total_bits": total_bits}
    if unread < 8:
        return {"result": "ACCEPTED whole", "padding_bits": unread, **result}
    return {"result": "ACCEPTED with unread bits", "unread_bits": unread, **result}


class Fault(Exception):
    """The machine could not finish a call; never a verdict on the bytes."""


class Machine:
    """The image of a client file plus a stack, heap and data area; call() runs one of its functions to its return."""

    def __init__(self, image):
        self.uc = unicorn.Uc(unicorn.UC_ARCH_X86, unicorn.UC_MODE_64)
        base = image.image_base
        self.uc.mem_map(base, (max(s.end for s in image.sections) - base + 0xFFF) & ~0xFFF)
        self.write(base, image.data[:0x1000])
        for s in image.sections:
            self.write(s.va, image.data[s.raw_offset : s.raw_offset + min(s.raw_size, s.virtual_size)])
        for address, size in REGIONS:
            self.uc.mem_map(address, size)
        self.write(TEB + 8, struct.pack("<QQ", STACK + 0x200000, STACK))  # stand-in 1: __chkstk reads gs:[8] and gs:[0x10]
        self.uc.reg_write(x86.UC_X86_REG_GS_BASE, TEB)
        self.stubs, self.fault, self.context = {}, None, None
        for n, (slot, name) in enumerate(sorted(image.imports().items())):
            self.stubs[IMPORT_STUBS + 16 * n] = self._import(name)
            self.write(slot, struct.pack("<Q", IMPORT_STUBS + 16 * n))
        self.uc.hook_add(unicorn.UC_HOOK_CODE, self._enter, begin=STUB, end=STUB + 0xFFFF)

    def _import(self, name):
        def stub(machine):
            if name not in STAND_IN_IMPORTS:
                raise Fault("the reader reached the import %s, which has no stand-in (it returns to 0x%x)"
                            % (name, machine.u64(machine.reg("RSP"))))
            return STAND_IN_IMPORTS[name]
        return stub

    def read(self, address, size):
        return bytes(self.uc.mem_read(address, size))

    def write(self, address, data):
        self.uc.mem_write(address, data)

    def u64(self, address):
        return struct.unpack("<Q", self.read(address, 8))[0]

    def reg(self, name):
        return self.uc.reg_read(getattr(x86, "UC_X86_REG_" + name))

    def arg(self, n):
        """Argument n (from 0) of the function whose first instruction is about to run (Windows x64)."""
        return self.reg(("RCX", "RDX", "R8", "R9")[n]) if n < 4 else self.u64(self.reg("RSP") + 0x28 + 8 * (n - 4))

    def hook(self, address, function):
        """When the code reaches address, function(machine) runs instead and its result is the return value."""
        self.stubs[address] = function
        if not STUB <= address < STUB + 0x10000:
            self.uc.hook_add(unicorn.UC_HOOK_CODE, self._enter, begin=address, end=address)

    def _enter(self, uc, address, size, _user):
        function = self.stubs.get(address)
        if function is None:
            return
        try:
            result = function(self)
        except Fault as fault:
            self.fault = fault
            uc.emu_stop()
            return
        rsp = self.reg("RSP")
        uc.reg_write(x86.UC_X86_REG_RAX, result)
        uc.reg_write(x86.UC_X86_REG_RIP, self.u64(rsp))
        uc.reg_write(x86.UC_X86_REG_RSP, rsp + 8)

    def call(self, address, *args, cap=INSTRUCTION_CAP):
        """Runs the function at address with up to four integer arguments and returns rax."""
        rsp = STACK + 0x100000 - 8  # rsp is 8 mod 16 at a function's first instruction, the return address on top
        self.write(rsp, struct.pack("<Q", SENTINEL))
        self.uc.reg_write(x86.UC_X86_REG_RSP, rsp)
        for name, value in zip(("RCX", "RDX", "R8", "R9"), args):
            self.uc.reg_write(getattr(x86, "UC_X86_REG_" + name), value)
        self.fault = None
        try:
            self.uc.emu_start(address, SENTINEL, count=cap)
        except unicorn.UcError as error:
            raise Fault("CPU error %s at 0x%x" % (error, self.reg("RIP"))) from error
        if self.fault:
            raise self.fault
        if self.reg("RIP") != SENTINEL:
            raise Fault("ran past the instruction cap of %d, at 0x%x" % (cap, self.reg("RIP")))
        return self.reg("RAX")

    def snapshot(self):
        mode = ctypes.c_int(unicorn.UC_CTL_CONTEXT_CPU | unicorn.UC_CTL_CONTEXT_MEMORY)
        self.uc.ctl(unicorn.UC_CTL_CONTEXT_MODE, unicorn.UC_CTL_IO_WRITE, mode)
        self.context = self.uc.context_save()

    def restore(self):
        self.uc.context_restore(self.context)


@dataclasses.dataclass(frozen=True)
class Row:
    id: int
    size: int
    sizer: int | None
    writer: int | None
    reader: int | None
    initialiser: int


class Oracle:
    """The machine of a client image with the message table its initialisers register; check() runs a reader."""

    def __init__(self, image):
        self.machine, self.table, self.reports, self.initialiser = Machine(image), {}, [], None
        self.space_scale = struct.unpack("<f", image.read(SPACE_SCALE, 4))[0]
        self.machine.write(NETWORK_GLOBAL, struct.pack("<Q", OBJECT))
        self.machine.write(OBJECT, struct.pack("<Q", VTABLE))
        self.machine.write(VTABLE, struct.pack("<Q", REGISTER))
        self.machine.hook(REGISTER, self._register)
        for self.initialiser in INITIALISERS:
            self.machine.call(self.initialiser, cap=5 * INSTRUCTION_CAP)
        self.initialiser = NETWORK_INITIALISER
        self.machine.call(NETWORK_INITIALISER, 0, OBJECT)  # the network object's constructor passes the object in rdx
        self.machine.hook(REPORT_ERROR, self._report)
        self.machine.snapshot()

    def _register(self, m):  # Register(this, id, size, sizer, writer, reader, mode): record 0x1403309a0
        message_id, size = m.arg(1) & 0xFFFFFFFF, m.arg(2) & 0xFFFFFFFF
        self.table[message_id] = Row(message_id, size, m.arg(3) or None, m.arg(4) or None, m.arg(5) or None, self.initialiser)
        return 0

    def _report(self, m):  # ReportError(_, _, descriptor, ...): the descriptor holds the biased UTF-16 message pointer
        address, text = m.u64(m.arg(2)) - TEXT_BIAS, b""
        while len(text) < 512 and (pair := m.read(address + len(text), 2)) != b"\0\0":
            text += pair
        self.reports.append(text.decode("utf-16-le", "replace"))
        return 0

    def check(self, message_id, data, cap=INSTRUCTION_CAP):
        row = self.table.get(message_id)
        if row is None:
            return {"result": "not_registered", "id": message_id, "why": "the id is not in the table the client's initialisers register"}
        if not row.reader:
            return {"result": "no_reader", "id": message_id, "why": "the client registers a writer only: it never receives this id"}
        m = self.machine
        m.restore()
        self.reports.clear()
        end = BUFFER + len(data)
        try:
            limit = int((m.call(SIZE_LIMIT, message_id) & 0xFFFFFFFF) * self.space_scale)
            m.write(BUFFER, data)
            m.write(CHUNK, struct.pack("<QQQQQ", len(data), len(data), BUFFER, 0, end))
            m.write(STREAM, struct.pack("<QI4xQQQQQ", STREAM_VTABLE, 0, CHUNK, BUFFER, 0, 0, NODE1))
            m.write(NODE1, struct.pack("<Q", NODE2))  # stand-in 3: a chain node that ends at the data's end (a guess)
            m.write(NODE2, struct.pack("<QQQQQQQQ", 0, 0, end, 0, end, 0, 0, 0))
            m.write(SPACE, struct.pack("<QQQQQ", limit, ARENA, HEAP, HEAP + ARENA, HEAP))
            record = m.call(ALLOCATE, SPACE, row.size)  # the dispatcher takes the record from the space first
            hresult = m.call(row.reader, STREAM, SPACE, record, cap=cap) & 0xFFFFFFFF
        except Fault as fault:
            return {"result": "fault", "id": message_id, "why": str(fault)}
        bits_read = (m.u64(STREAM + 0x18) - BUFFER) * 8 + m.u64(STREAM + 0x20)
        return {**classify(hresult, bits_read, 8 * len(data)), "id": message_id, "client_text": list(self.reports)}


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="client_oracle.py", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("table")
    one = commands.add_parser("check")
    one.add_argument("id", type=lambda text: int(text, 0))
    one.add_argument("hex", type=bytes.fromhex)
    args = parser.parse_args(argv[1:])
    path = os.environ.get("WILDSTAR_CLIENT_EXE")
    if unicorn is None or not path:
        print("client_oracle: run under $GENESIS_ORACLE_PYTHON (scripts/setup/oracle_venv.sh) with WILDSTAR_CLIENT_EXE set", file=sys.stderr)
        return 2
    try:
        image = ClientPE(Path(path))
    except (OSError, ValueError) as error:
        print("client_oracle: %s: %s" % (path, error), file=sys.stderr)
        return 2
    try:
        oracle = Oracle(image)
    except Fault as fault:
        print("client_oracle: an initialiser of the client faulted: %s" % fault, file=sys.stderr)
        return 2
    if args.command == "table":
        for row in oracle.table.values():
            print(json.dumps(dataclasses.asdict(row)))
    else:
        print(json.dumps(oracle.check(args.id, args.hex)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
