"""client_oracle.py against WildStar64.exe, through its command line and its library under the oracle venv.

The tool needs unicorn, so each test runs it as a subprocess under $GENESIS_ORACLE_PYTHON (the venv that
scripts/setup/oracle_venv.sh builds); this file itself runs on the system python. Expected values come from
the fact records named at each test (WildStar64.exe, SHA-256 565c2fa1...fe0b10), not from the tool.
Run: scripts/workflow/with_env python3 -I .claude/skills/decoding-the-client/scripts/test_client_oracle.py
"""

import hashlib
import json
import os
import random
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))

import check_support as cs  # noqa: E402
import ghidra_env  # noqa: E402

TOOL = SCRIPTS / "client_oracle.py"
PLANTED_CODE = 0x140001000  # the first code address of the fake image the import-fault test builds: not a client fact
PLANTED_RETURN = 0x140001006  # the address after its 6-byte call: not a client fact
INITIALISER_A = 0x14006C290  # static initialiser that registers 1,104 ids (client fact record 0x1403309a0)
INITIALISER_B = 0x1400A8190  # static initialiser that registers 28 ids (client fact record 0x1403309a0)
NETWORK_INITIALISER = 0x140333850  # RegisterNetworkMessages: ids 0, 1 and 2 (client fact record 0x140333850)
WHOLE, UNREAD, REFUSED = "ACCEPTED whole", "ACCEPTED with unread bits", "REFUSED"

# vector.opcode.0xf1.body: 3 (2 bits), 0x12345678 (32 bits), 0xAB (8 bits), 500 (32 bits) = 74 bits
BODY_F1 = bytes.fromhex("e359d148acd207000000")
# vector.opcode.0x3db.body: 351 bits, 44 bytes
BODY_3DB = bytes.fromhex(
    "0100007f" "c05d" "0102030405060708090a0b0c0d0e0f10" "88776655" "0a" "4e00" "6500" "7800" "7500" "7300" "34120000" "7bf36a"
)
# vector.opcode.0x761.body: one realm and one text group, 734 bits, 92 bytes
BODY_761 = bytes.fromhex(
    "1032547698badcfe" "01000000" "07000000" "04" "62006300" "11110000" "10000000" "76" "24240000"
    "a0a1a2a3a4a5a6a7a8a9aaabacadaeaf"
    "ff7f0200008040180012121212121212121494941415959555000000c0cc0c0080800019008118c01800"
)
# the same record: no realms and no groups, 128 bits
BODY_761_EMPTY = bytes.fromhex("05000000000000000000000000000000")


def oracle_python() -> str:
    python = os.environ.get("GENESIS_ORACLE_PYTHON")
    if not python or not os.path.exists(python):
        raise AssertionError(
            "GENESIS_ORACLE_PYTHON must name the python of the oracle venv; "
            "build the venv with scripts/setup/oracle_venv.sh and run the test through scripts/workflow/with_env"
        )
    return python


def tool_env(**extra: str) -> dict:
    env = dict(os.environ)
    env["WILDSTAR_CLIENT_EXE"] = str(cs.client_exe())
    env.update(extra)
    return env


def run_tool(*args: str, env: dict | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        [oracle_python(), "-I", str(TOOL), *args],
        capture_output=True, text=True, env=env or tool_env(), timeout=600,
    )


def table_rows() -> list[dict]:
    done = run_tool("table")
    assert done.returncode == 0, done.stderr
    return [json.loads(line) for line in done.stdout.splitlines()]


def check(message_id: int, body: bytes) -> dict:
    done = run_tool("check", hex(message_id), body.hex())
    assert done.returncode == 0, done.stderr
    return json.loads(done.stdout)


def run_snippet(code: str, job: dict | None = None) -> object:
    """Runs code under the oracle venv with the job as JSON on stdin; its stdout is one JSON value."""
    prelude = "import json, sys\nsys.path.insert(0, %r)\nimport client_oracle as co\n" % str(SCRIPTS)
    done = subprocess.run(
        [oracle_python(), "-I", "-c", prelude + code],
        input=json.dumps(job or {}), capture_output=True, text=True, env=tool_env(), timeout=900,
    )
    assert done.returncode == 0, done.stderr[-2000:]
    return json.loads(done.stdout)


def sweep_bodies() -> list[bytes]:
    """The six bodies of the sweep (marked guesses): empty, 64 zeros, 40 random, two of 300 random, 64 x 0xff."""
    rnd = random.Random(1)
    return [
        b"", bytes(64), bytes(rnd.randrange(256) for _ in range(40)),
        bytes(rnd.randrange(256) for _ in range(300)), bytes(rnd.randrange(256) for _ in range(300)), b"\xff" * 64,
    ]


def lowest_id_of_each_reader(rows: list[dict]) -> dict[int, int]:
    first: dict[int, int] = {}
    for row in sorted(rows, key=lambda r: r["id"]):
        if row["reader"]:
            first.setdefault(row["reader"], row["id"])
    return first


@cs.needs_client
class ClientOracleTest(unittest.TestCase):
    def test_the_table_the_initialisers_build_has_1135_rows_769_with_a_reader_and_462_reader_functions(self):
        # a first row: the exe is the one the counts were measured on (as test_client_pe.py checks)
        blob = cs.client_exe().read_bytes()
        self.assertEqual(hashlib.sha256(blob).hexdigest(), ghidra_env.CLIENT_SHA256)
        rows = table_rows()
        # fact record 0x1403309a0 (RegisterMessage): 1,132 registrations, and the network object's own ids 0, 1 and 2 (record 0x140333850)
        self.assertEqual(len(rows), 1135)
        self.assertEqual(len({r["id"] for r in rows}), 1135)
        self.assertEqual(sum(1 for r in rows if r["reader"]), 769)  # the same record: 35 + 731 = 766 with a reader, and the three network ids
        self.assertEqual(sum(1 for r in rows if r["writer"]), 404)  # the same record: 401 with a writer, and the three network ids
        self.assertEqual(len({r["reader"] for r in rows if r["reader"]}), 462)  # measured by running the initialisers (the network ids' two readers are shared with other ids); no fact record holds the distinct-reader count
        self.assertEqual(sum(1 for r in rows if r["initialiser"] == INITIALISER_A), 1104)
        self.assertEqual(sum(1 for r in rows if r["initialiser"] == INITIALISER_B), 28)
        self.assertEqual({r["id"] for r in rows if r["initialiser"] == NETWORK_INITIALISER}, {0, 1, 2})

    def test_the_network_layers_ids_0_1_and_2_have_readers_that_judge_the_ping_pong_and_close_notice_bodies(self):
        # records opcode.0x0 and opcode.0x1: one 8-bit number (reader 0x14007b1d0); opcode.0x2: an empty body (reader 0x14007d8e0)
        rows = {r["id"]: r for r in table_rows()}
        self.assertEqual([rows[i]["reader"] for i in (0, 1, 2)], [0x14007B1D0, 0x14007B1D0, 0x14007D8E0])
        for message_id, body, result, bits in ((0, b"\x05", WHOLE, 8), (1, b"\x05", WHOLE, 8), (2, b"", WHOLE, 0)):
            with self.subTest(whole=message_id):
                answer = check(message_id, body)
                self.assertEqual((answer["result"], answer["bits_read"], answer["total_bits"]), (result, bits, 8 * len(body)))
        empty_pong = check(1, b"")  # no number to read: the reader fails (measured on the exe, 0x80070026 as for a cut body)
        self.assertEqual((empty_pong["result"], empty_pong["hresult"]), (REFUSED, 0x80070026))
        long_pong = check(1, b"\x07\x08")  # the reader takes 8 bits and leaves the second byte
        self.assertEqual((long_pong["result"], long_pong["unread_bits"]), (UNREAD, 8))
        close_with_body = check(2, b"\x01")  # the empty reader reads nothing
        self.assertEqual((close_with_body["result"], close_with_body["unread_bits"]), (UNREAD, 8))

    def test_an_id_the_table_lacks_and_an_id_with_no_reader_are_typed_results_not_verdicts(self):
        rows = {r["id"]: r for r in table_rows()}
        absent = next(i for i in range(0x4000, 0x5000) if i not in rows)
        self.assertEqual(check(absent, b"\0")["result"], "not_registered")
        # 0xF2 is registered with a writer and no reader (measured from the table: the client never receives it)
        self.assertTrue(rows[0xF2]["writer"] and not rows[0xF2]["reader"])
        result = check(0xF2, b"\0")
        self.assertEqual(result["result"], "no_reader")
        self.assertNotIn(result["result"], (WHOLE, UNREAD, REFUSED))

    def test_the_saved_bodies_of_0xf1_0x3db_and_0x761_are_accepted_whole_with_the_facts_bit_counts_and_refused_cut_by_one_byte(self):
        self.assertEqual((len(BODY_F1), len(BODY_3DB), len(BODY_761)), (10, 44, 92))
        whole = [(0xF1, BODY_F1, 74), (0x3DB, BODY_3DB, 351), (0x761, BODY_761, 734), (0x761, BODY_761_EMPTY, 128)]
        for message_id, body, bits in whole:
            with self.subTest(whole=hex(message_id), bytes=len(body)):
                result = check(message_id, body)
                self.assertEqual(result["result"], WHOLE)
                self.assertEqual((result["bits_read"], result["total_bits"]), (bits, 8 * len(body)))
        # each body less its last byte; 0xF1 and 0x3DB as their records say, 0x761 as measured (its record gives no cut)
        cut = [(0xF1, BODY_F1, 72), (0x3DB, BODY_3DB, 344), (0x761, BODY_761, 728)]
        for message_id, body, bits in cut:
            with self.subTest(cut=hex(message_id)):
                result = check(message_id, body[:-1])
                self.assertEqual(result["result"], REFUSED)
                self.assertEqual(result["hresult"], 0x80070026)
                self.assertEqual(result["bits_read"], bits)
        # a realm count of 0xffffffff in 0x761 (bytes 8 to 11): the client's own text (measured on the exe)
        corrupt = check(0x761, BODY_761[:8] + b"\xff\xff\xff\xff" + BODY_761[12:])
        self.assertEqual(corrupt["result"], REFUSED)
        self.assertEqual((corrupt["hresult"], corrupt["bits_read"]), (0x80004005, 96))
        self.assertEqual(corrupt["client_text"], ["Message size exceeds remaining!"])

    def test_a_reader_that_reaches_an_unstubbed_import_or_runs_past_the_instruction_cap_is_a_fault_not_a_verdict(self):
        # A fake image of a few bytes of code (what Machine reads of a ClientPE); the third row runs the real
        # reader of 0xF1 under a cap of 10 instructions, which is the Oracle.check path from a fault to a result.
        answer = run_snippet(
            """
from client_pe import ClientPE, Section

BASE = 0x140000000

class FakeImage:
    image_base = BASE

    def __init__(self, code, imports):
        self.data = code
        self.sections = [Section(".text", BASE + 0x1000, 0x1000, 0, len(code), True)]
        self._imports = imports

    def imports(self):
        return self._imports

def run(code, imports):
    try:
        return {"returned": co.Machine(FakeImage(code, imports)).call(BASE + 0x1000)}
    except co.Fault as fault:
        return {"fault": str(fault)}

job = json.load(sys.stdin)
print(json.dumps({
    "import": run(bytes.fromhex("ff15fa070000c3"), {BASE + 0x1800: "kernel32.dll!NotStubbed"}),
    "cap": run(bytes.fromhex("ebfe"), {}),
    "plain": run(bytes.fromhex("b82a000000c3"), {}),
    "unmapped": run(bytes.fromhex("48a10000000000000000c3"), {}),
    "real": co.Oracle(ClientPE(job["exe"])).check(0xF1, bytes.fromhex(job["body"]), cap=10),
}))
""",
            {"exe": str(cs.client_exe()), "body": BODY_F1.hex()},
        )
        # call [rip+0x7fa] at the image base + 0x1000 reads the slot at base + 0x1800 and returns to base + 0x1006
        self.assertIn("kernel32.dll!NotStubbed", answer["import"]["fault"])
        self.assertIn(hex(PLANTED_RETURN), answer["import"]["fault"])
        # jmp $ at the code start never ends
        self.assertIn("instruction cap", answer["cap"]["fault"])
        self.assertIn(hex(PLANTED_CODE), answer["cap"]["fault"])
        # mov rax, [0] reads unmapped memory: the CPU's error is a fault with the address, never a verdict
        self.assertIn("CPU error", answer["unmapped"]["fault"])
        self.assertEqual(answer["plain"], {"returned": 42})  # mov eax, 42; ret: the machine does return
        self.assertEqual(answer["real"]["result"], "fault")
        self.assertIn("instruction cap", answer["real"]["why"])
        self.assertNotIn(answer["real"]["result"], (WHOLE, UNREAD, REFUSED))

    def test_a_missing_or_non_pe_exe_ends_the_tool_with_exit_2_and_its_path(self):
        # ClientPE raises ValueError("not an MZ file") for a file that is not a PE (client_pe.py:46-49)
        with tempfile.TemporaryDirectory() as folder:
            absent = Path(folder) / "absent.exe"
            junk = Path(folder) / "junk.exe"
            junk.write_bytes(b"this is not a PE file")
            for path in (absent, junk):
                with self.subTest(path=path.name):
                    done = run_tool("table", env=tool_env(WILDSTAR_CLIENT_EXE=str(path)))
                    self.assertEqual(done.returncode, 2)
                    self.assertIn(str(path), done.stderr)
                    self.assertEqual(done.stdout, "")

    def test_a_restored_machine_gives_the_results_of_a_fresh_one_on_the_sample_of_checks(self):
        # 0 of 2,772 checks differed over all readers when measured; this is the cheap guard of that measurement
        first = lowest_id_of_each_reader(table_rows())
        sample = [first[reader] for reader in random.Random(1).sample(sorted(first), 40)]
        pairs = run_snippet(
            """
from client_pe import ClientPE

job = json.load(sys.stdin)
image = ClientPE(job["exe"])
restored = co.Oracle(image)
pairs = []
for message_id in job["ids"]:
    for body in job["bodies"]:
        data = bytes.fromhex(body)
        pairs.append([restored.check(message_id, data), co.Oracle(image).check(message_id, data)])
print(json.dumps(pairs))
""",
            {"exe": str(cs.client_exe()), "ids": sample, "bodies": [b.hex() for b in sweep_bodies()]},
        )
        self.assertEqual(len(pairs), 40 * 6)
        self.assertEqual([pair for pair in pairs if pair[0] != pair[1]], [])

    def test_every_reader_of_the_table_runs_on_six_bodies_without_a_fault(self):
        # 462 readers x 6 bodies, 0 faults when measured with the five stand-ins (the TlsGetValue and TlsSetValue
        # pair on AllocateMessageSpace's error path are two of the five)
        rows = table_rows()
        first = lowest_id_of_each_reader(rows)
        self.assertEqual(len(first), 462)
        ids = sorted(first.values())
        answer = run_snippet(
            """
from client_pe import ClientPE

job = json.load(sys.stdin)
oracle = co.Oracle(ClientPE(job["exe"]))
print(json.dumps({str(i): [oracle.check(i, bytes.fromhex(b)) for b in job["bodies"]] for i in job["ids"]}))
""",
            {"exe": str(cs.client_exe()), "ids": ids, "bodies": [b.hex() for b in sweep_bodies()]},
        )
        results = [result for per_body in answer.values() for result in per_body]
        self.assertEqual(len(results), 462 * 6)
        self.assertEqual([r for r in results if r["result"] == "fault"], [])
        self.assertEqual({r["result"] for r in results} - {WHOLE, UNREAD, REFUSED}, set())
        by_id = {r["id"]: r for r in rows}
        for special in (0x30101, 0x30201):  # the two readers that faulted before the TEB, the log and the chain stand-ins
            with self.subTest(special=hex(special)):
                self.assertTrue(by_id[special]["reader"])
                own = answer[str(first[by_id[special]["reader"]])]
                self.assertEqual(len(own), 6)
                self.assertEqual({r["result"] for r in own} - {WHOLE, UNREAD, REFUSED}, set())


if __name__ == "__main__":
    unittest.main(verbosity=2)
