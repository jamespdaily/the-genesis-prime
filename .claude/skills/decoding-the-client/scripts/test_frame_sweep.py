"""frame_sweep.py's folding of server frames into one verdict line per (id, verdict), with a fake oracle.

The verdicts come from client_oracle.classify and the oracle's own answer shapes (not_registered, no_reader, fault), so
the rows are what Oracle.check returns, without the exe or unicorn: this file runs on the system python. The frames of the
real committed session, judged by the real oracle, are tested from Gleam (test/tools/server_frames_test.gleam).
Run: python3 -I .claude/skills/decoding-the-client/scripts/test_frame_sweep.py

The test methods carry the names of the step's test list, which unittest's default prefix would not find: load_tests
collects every method whose name ends in _test.
"""

import sys
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))

import client_oracle as oracle  # noqa: E402
import frame_sweep as sweep  # noqa: E402

FOLDER = "sittings/2026-12-19-014544"
GAME = "genesis_prime.game.connection-27.jsonl"
CLIENT_TEXT = "Message size exceeds remaining!"  # the client's own text for a refused 0x761 (test_client_oracle.py)


def frame(message_id: int, body: str, line: int = 5, depth: int = 1, file: str = GAME) -> sweep.Frame:
    return sweep.Frame(FOLDER, file, line, depth, message_id, bytes.fromhex(body))


def tsv(message_id: str, body: str, line: int = 5, depth: int = 1, file: str = GAME) -> str:
    return "\t".join([FOLDER, file, str(line), str(depth), message_id, body])


def refused(bits_read: int = 40, total_bits: int = 64) -> dict:
    return {**oracle.classify(0x80070026, bits_read, total_bits), "client_text": [CLIENT_TEXT]}


def accepted(bits_read: int, total_bits: int) -> dict:
    return {**oracle.classify(0, bits_read, total_bits), "client_text": []}


def unread(bits_read: int = 40, total_bits: int = 64) -> dict:
    return accepted(bits_read, total_bits)


def whole(total_bits: int = 64) -> dict:
    return accepted(total_bits - 3, total_bits)


NO_READER = {"result": "no_reader", "id": 7, "why": "the client registers a writer only: it never receives this id"}
NOT_REGISTERED = {"result": "not_registered", "id": 9, "why": "the id is not in the table the client's initialisers register"}
NETWORK = {"result": "not_registered", "id": 1, "why": "ids 0, 1 and 2 are the network layer's own: the dispatcher handles them (0x140331990)"}
FAULT = {"result": "fault", "id": 7, "why": "reader reached an unstubbed import kernel32.dll!Sleep"}


def judged(answers: dict):
    """A fake Oracle.check that answers from a table of (id, body hex) and counts its calls."""
    calls = []

    def check(message_id: int, body: bytes) -> dict:
        calls.append((message_id, body))
        return answers[(message_id, body.hex())]

    check.calls = calls
    return check


def sweep_lines(texts: list[str], answers: dict) -> list[str]:
    found = sweep.rows(sweep.collect(sweep.parse_frame(text) for text in texts), judged(answers))
    return [sweep.line_of(row) for row in found]


class FrameSweepTest(unittest.TestCase):
    def a_refused_body_is_listed_with_folder_file_line_id_and_the_clients_text_test(self):
        lines = sweep_lines([tsv("0x0191", "00112233aabbccdd", line=12)], {(0x191, "00112233aabbccdd"): refused()})
        self.assertEqual(len(lines), 1)
        for part in ("0x0191", "REFUSED", FOLDER, GAME, "line 12", CLIENT_TEXT, "40 of 64 bits read"):
            with self.subTest(part=part):
                self.assertIn(part, lines[0])

    def a_body_with_8_or_more_unread_bits_is_listed_with_both_bit_counts_test(self):
        # 8 unread bits is the least that is not padding (client_oracle.classify); 7 is padding and so accepted whole
        answers = {(0x244, "aa" * 8): unread(56, 64), (0x245, "bb" * 8): accepted(57, 64)}
        lines = sweep_lines([tsv("0x0244", "aa" * 8), tsv("0x0245", "bb" * 8)], answers)
        by_id = {line.split()[0]: line for line in lines}
        self.assertIn("ACCEPTED with unread bits", by_id["0x0244"])
        self.assertIn("56 of 64 bits read", by_id["0x0244"])
        self.assertIn("8 bits unread", by_id["0x0244"])
        self.assertIn("ACCEPTED whole", by_id["0x0245"])
        self.assertNotIn("unread", by_id["0x0245"])

    def an_id_with_no_reader_or_not_registered_is_listed_as_a_message_the_client_cannot_read_test(self):
        answers = {(7, "01"): NO_READER, (9, "02"): NOT_REGISTERED, (1, "03"): NETWORK}
        lines = sweep_lines([tsv("7", "01"), tsv("9", "02"), tsv("1", "03")], answers)
        by_id = {line.split()[0]: line for line in lines}
        self.assertIn("no reader", by_id["0x0007"])
        self.assertIn("the client registers a writer only", by_id["0x0007"])
        self.assertIn("no reader", by_id["0x0009"])
        self.assertIn("not in the table", by_id["0x0009"])
        # ids 0, 1 and 2 belong to the network layer, which no reader judges: not the same row as a missing reader
        self.assertIn("network layer", by_id["0x0001"])
        self.assertNotIn("no reader", by_id["0x0001"])

    def a_fault_is_listed_as_not_judged_and_is_never_counted_accepted_test(self):
        lines = sweep_lines([tsv("7", "01")], {(7, "01"): FAULT})
        self.assertEqual(len(lines), 1)
        self.assertIn("not judged", lines[0])
        self.assertIn("unstubbed import", lines[0])
        self.assertNotIn("ACCEPTED", lines[0])
        found = sweep.rows(sweep.collect([frame(7, "01")]), judged({(7, "01"): FAULT}))
        self.assertEqual([row.verdict for row in found], [sweep.NOT_JUDGED])
        self.assertEqual(sweep.exit_code(found), 1)

    def the_exit_code_is_1_for_any_refused_unread_or_no_reader_frame_and_0_for_none_test(self):
        cases = [
            ("no frames", [], 0),
            ("all accepted whole", [(0x10, "aa", whole())], 0),
            ("accepted whole and network layer", [(0x10, "aa", whole()), (1, "bb", NETWORK)], 0),
            ("one refused", [(0x10, "aa", whole()), (0x11, "bb", refused())], 1),
            ("one unread", [(0x10, "aa", whole()), (0x11, "bb", unread())], 1),
            ("one with no reader", [(0x10, "aa", whole()), (7, "bb", NO_READER)], 1),
            ("one not registered", [(0x10, "aa", whole()), (9, "bb", NOT_REGISTERED)], 1),
            ("one not judged", [(0x10, "aa", whole()), (7, "bb", FAULT)], 1),
        ]
        for name, frames, expected in cases:
            with self.subTest(name):
                answers = {(message_id, body): result for message_id, body, result in frames}
                found = sweep.rows(sweep.collect(frame(message_id, body) for message_id, body, _ in frames), judged(answers))
                self.assertEqual(sweep.exit_code(found), expected)

    def the_same_verdicts_come_with_and_without_the_one_judgement_per_distinct_frame_test(self):
        answers = {
            (0x10, "aa"): whole(),
            (0x10, "ab"): whole(),
            (0x11, "bb"): refused(),
            (0x11, "bc"): unread(),
            (0x11, "bd"): refused(24, 32),
            (7, "cc"): NO_READER,
            (0x12, "dd"): FAULT,
        }
        frames = [
            frame(0x10, "aa", line=1),
            frame(0x11, "bb", line=2),
            frame(0x10, "aa", line=3),
            frame(0x10, "ab", line=4),
            frame(0x11, "bd", line=5),
            frame(0x11, "bb", line=6),
            frame(0x11, "bc", line=7),
            frame(7, "cc", line=8),
            frame(0x12, "dd", line=9),
            frame(0x10, "aa", line=10),
        ]
        once = judged(answers)
        deduplicated = sweep.rows(sweep.collect(frames), once)
        self.assertEqual(len(once.calls), 7, "each distinct (id, body) is judged once")
        self.assertEqual(len(set(once.calls)), 7)

        every = judged(answers)
        naive: dict[tuple[int, str], list] = {}
        for each in frames:  # one judgement per frame: the fold the deduplication must equal
            verdict, _ = sweep.verdict_of(every(each.message_id, each.body))
            entry = naive.setdefault((each.message_id, verdict), [0, each.line])
            entry[0] += 1
        self.assertEqual(len(every.calls), len(frames))
        self.assertEqual(
            sorted(((row.message_id, row.verdict), [row.count, row.first.line]) for row in deduplicated),
            sorted((key, entry) for key, entry in naive.items()),
        )
        self.assertEqual(sweep.exit_code(deduplicated), 1)


def load_tests(loader, tests, pattern):
    named = unittest.TestLoader()
    named.testMethodPrefix = ""
    named.testNamePatterns = ["*_test"]
    return unittest.TestSuite([named.loadTestsFromTestCase(FrameSweepTest)])


if __name__ == "__main__":
    unittest.main(verbosity=2)
