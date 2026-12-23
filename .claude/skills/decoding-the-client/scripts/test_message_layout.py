"""message_layout.py against WildStar64.exe: every schema message against the client's reader and writer, the
differences it must report on altered copies of the schema, and the rows it drafts.

The tool needs unicorn, so each test runs it under the oracle venv's python; this file runs on the system python.
Expected widths come from the schema rows and fact records named at each test (WildStar64.exe), not from the tool.
Run: scripts/workflow/with_env python3 -I .claude/skills/decoding-the-client/scripts/test_message_layout.py
"""

import re
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))

import check_support as cs  # noqa: E402
from message_layout import SCHEMA, Schema, built_body  # noqa: E402

TOOL = SCRIPTS / "message_layout.py"
# The messages the tool cannot compare, {id: why}. A message is added only with its reason, and never one whose layout
# differs from the client's.
NOT_COMPARED: dict[int, str] = {}


def check(*ids: int, schema: str | None = None) -> tuple[int, list[str], str]:
    """The exit code, the lines that name a message, and the summary line of `message_layout.py check`."""
    with tempfile.TemporaryDirectory() as folder:
        args = [str(TOOL), "check"]
        if schema is not None:
            copy = Path(folder) / "schema.toml"
            copy.write_text(schema, encoding="utf-8")
            args += ["--schema", str(copy)]
        done = cs.run_oracle(*args, *(hex(i) for i in ids))
    lines = done.stdout.splitlines()
    summary = lines[-1] if lines else done.stderr[-2000:]
    return done.returncode, lines[:-1], summary


def altered(key: int | str, change, text: str | None = None) -> str:
    """The schema's text, or `text`, with the lines of one block passed through `change`: a message by its id, a record
    or union by its name."""
    text = SCHEMA.read_text(encoding="utf-8") if text is None else text
    head = "id = 0x%04X" % key if isinstance(key, int) else 'name = "%s"' % key
    block = re.search(r"^%s\n.*?(?=^\[\[|\Z)" % head, text, re.M | re.S)
    rows = block.group(0).splitlines(keepends=True)
    changed = "".join(change(rows))
    assert changed != block.group(0), "the alteration changed nothing"
    return text[: block.start()] + changed + text[block.end() :]


def appended(name: str, spec: str):
    """A change that adds one field after the last."""
    def change(rows):
        end = rows.index("]\n")
        return rows[:end] + ['  { name = "%s", %s },\n' % (name, spec)] + rows[end:]
    return change


def widened(name: str, old: int, new: int):
    """A change of one field's width."""
    return lambda rows: [
        row.replace("bits = %d," % old, "bits = %d," % new) if 'name = "%s"' % name in row else row for row in rows
    ]


def swapped(first: str, second: str):
    """A change that exchanges the rows of two neighbouring fields."""
    def change(rows):
        a = next(i for i, row in enumerate(rows) if 'name = "%s"' % first in row)
        assert 'name = "%s"' % second in rows[a + 1], "the two fields are not neighbours"
        return rows[:a] + [rows[a + 1], rows[a]] + rows[a + 2 :]
    return change


def run_planted(body: str):
    """The tool run from a script of the test's own, which may replace its parts before `body` calls them."""
    return cs.run_oracle("-c", "import sys\nsys.path.insert(0, %r)\nimport client_oracle, message_layout\n" % str(SCRIPTS) + body)


def draft(message_id: int) -> tuple[str, dict]:
    done = cs.run_oracle(str(TOOL), "draft", hex(message_id))
    assert done.returncode == 0, done.stderr[-2000:]
    return done.stdout, tomllib.loads(done.stdout)


# One decor entry, in order (fact record opcode.0x4de.decor_entry: 700 bits).
DECOR = (
    [("residence_realm", 14), ("residence_id", 64), ("decor_id", 64), ("decor_type", 32), ("mannequin", 32),
     ("hook_index", 32), ("second_hook", 32), ("plot_index", 32)]
    + [(name, "float32") for name in ("scale", "x", "y", "z", "turn_x", "turn_y", "turn_z", "turn_w")]
    + [("decor_info_id", 32), ("prop_unit_id", 32), ("parent_decor_id", 64), ("colour_shift_id", 14)]
)


def number_row(name: str, width) -> str:
    """One field row of a planted layout: a width in bits, or float32."""
    kind = 'kind = "float32"' if width == "float32" else 'kind = "unsigned", bits = %d' % width
    return '  { name = "%s", %s },\n' % (name, kind)


def with_decor(entry) -> str:
    """The schema with message 0x4de added: a count, the messages remaining, then count entries (opcode.0x4de)."""
    return SCHEMA.read_text(encoding="utf-8") + (
        '\n[[record]]\nname = "planted_decor"\nfields = [\n' + "".join(number_row(*f) for f in entry) + "]\n"
        '\n[[message]]\nid = 0x04DE\nname = "planted_residence_decor"\ndirection = "server_to_client"\nfields = [\n'
        + number_row("decor_count", 32) + number_row("messages_remaining", 32)
        + '  { name = "decor", kind = "array", count_field = "decor_count", element = "planted_decor" },\n]\n'
    )


class BuiltBodyTest(unittest.TestCase):
    """The parts no client message reaches, so they are tested without the client."""

    def test_each_count_field_gets_its_own_count(self):
        # with one count for both, two arrays whose counts were exchanged would build the same body
        fields = [{"name": name, "kind": "unsigned", "bits": 8} for name in ("first_count", "second_count")] + [
            {"name": name, "kind": "array", "count_field": name[:-1] + "_count", "element": "unsigned", "element_bits": 4}
            for name in ("firsts", "seconds")
        ]
        body, plan = built_body(Schema([], {}, {}), fields, 2, 0)
        self.assertNotEqual(body[0], body[1])
        for index, name in enumerate(("firsts", "seconds")):
            self.assertEqual(sum(path.startswith(name + "[") for path, _, _ in plan), body[index], plan)


@cs.needs_client
class MessageLayoutTest(unittest.TestCase):
    def assert_matches(self, message_id: int, schema: str | None = None):
        code, lines, summary = check(message_id, schema=schema)
        self.assertEqual((code, lines), (0, []), summary)
        self.assertIn("0 differ, 0 faulted, 0 not compared", summary)

    def assert_differs(self, message_id: int, schema: str, *words: str):
        code, lines, summary = check(message_id, schema=schema)
        self.assertEqual(code, 1, summary)
        self.assertEqual(len(lines), 1, lines)
        for word in ("DIFFERS 0x%04X" % message_id, *words):
            self.assertIn(word, lines[0])

    def test_every_schema_message_matches_the_client(self):
        messages = tomllib.loads(SCHEMA.read_text(encoding="utf-8"))["message"]
        code, lines, summary = check()
        self.assertEqual([line for line in lines if not line.startswith("NOT COMPARED")], [])
        not_compared = [int(line.split()[2], 16) for line in lines if line.startswith("NOT COMPARED")]
        self.assertEqual(sorted(not_compared), sorted(NOT_COMPARED), lines)
        self.assertEqual(code, 0, summary)
        self.assertIn("message_layout: %d messages," % len(messages), summary)

    def test_a_changed_width_is_reported(self):
        for message_id, field, old, direction in (
            (0x0817, "spell4_id", 18, "server_to_client"),  # read by the client
            (0x00C5, "challenge_id", 14, "client_to_server"),  # written by the client
        ):
            with self.subTest(direction):
                self.assert_differs(
                    message_id, altered(message_id, widened(field, old, old + 1)),
                    "field %s:" % field, "%d bits" % (old + 1), "%d bits" % old,
                )

    def test_two_swapped_fields_are_reported(self):
        # opcode.0x3: a 16-bit value, then a 5-bit one; opcode.0xc5: a 14-bit id, then a 5-bit choice
        self.assert_differs(0x0003, altered(0x0003, swapped("unread_6", "unread_7")), "field unread_7:", "5 bits", "16 bits")
        self.assert_differs(0x00C5, altered(0x00C5, swapped("challenge_id", "choice")), "field choice:", "5 bits", "14 bits")

    def test_an_array_is_compared_by_its_count_and_one_entry(self):
        self.assertEqual(sum(32 if width == "float32" else width for _, width in DECOR), 700)
        self.assert_matches(0x04DE, with_decor(DECOR))
        short = DECOR[:-1] + [("colour_shift_id", 13)]
        self.assert_differs(0x04DE, with_decor(short), "field decor[0].colour_shift_id:", "13 bits", "14 bits")

    def test_a_text_field_is_compared(self):
        self.assert_matches(0x0416)  # opcode.0x416: the name and the realm name, both wide texts
        as_number = altered(0x0416, lambda rows: [
            row.replace('kind = "wide_text"', 'kind = "unsigned", bits = 8') if 'name = "realm_name"' in row else row
            for row in rows
        ])
        self.assert_differs(0x0416, as_number, "field realm_name:", "8 bits", "a text")

    def test_bits_read_inline_are_counted(self):
        # opcode.0x817: 18 bits, then 8 that the reader takes without the call the other widths go through
        self.assert_matches(0x0817)
        without = altered(0x0817, lambda rows: [row for row in rows if 'name = "index"' not in row])
        self.assert_differs(0x0817, without, "after the last field", "8 bits more")

    def test_a_joined_read_equals_its_parts(self):
        # opcode.0x252: three 32-bit values, read as 12 raw bytes
        self.assert_matches(0x0252)
        self.assert_differs(0x0252, altered(0x0252, widened("pve_quest_id", 32, 24)), "after the last field", "8 bits more")

    def test_a_field_inside_a_block_starts_and_ends_on_a_byte(self):
        # opcode.0x252: three 32-bit values read as 12 raw bytes; one bit moved between two keeps the total
        moved = altered(0x0252, lambda rows: widened("pve_quest_id", 32, 31)(widened("pvp_quest_id", 32, 33)(rows)))
        self.assert_differs(0x0252, moved, "field pvp_quest_id:", "33 bits", "a block")

    def test_draft_prints_the_rows_of_an_unbuilt_message(self):
        with self.subTest("a written message: opcode.0x149, a location in 9 bits and a bag index in 32"):
            text, rows = draft(0x0149)
            self.assertEqual([(f["kind"], f["bits"]) for f in rows["fields"]], [("unsigned", 9), ("unsigned", 32)], text)
            self.assertEqual([f["open"] for f in rows["fields"]], ["What is field_1?", "What is field_2?"])
        with self.subTest("a counted part: opcode.0x4de"):
            text, rows = draft(0x04DE)
            count, remaining, array = rows["fields"]
            self.assertEqual((count["bits"], remaining["bits"]), (32, 32), text)
            self.assertEqual((array["kind"], array["count_field"]), ("array", count["name"]), text)
            entry = {r["name"]: r["fields"] for r in rows["record"]}[array["element"]]
            self.assertEqual(sum(f["bits"] for f in entry), 700, text)
        with self.subTest("two arrays of one count: opcode.0x50b, entries of 700 bits and then a bit for each"):
            text, rows = draft(0x050B)
            entries, flags = rows["fields"][-2:]
            self.assertEqual((entries["kind"], flags["counted_by"], flags["element_bits"]), ("array", entries["name"], 1), text)

    def test_a_whole_frame_no_write_shows_is_not_a_match(self):
        # opcode.0xc5 ends with its 32-bit value, so no write of the client has a frame after it
        schema = altered(0x00C5, appended("planted_frame", 'kind = "whole_frame"'))
        code, lines, summary = check(0x00C5, schema=schema)
        self.assertEqual(len(lines), 1, summary)
        self.assertIn("NOT COMPARED 0x00C5", lines[0])
        self.assertIn("whole frame planted_frame", lines[0])

    def test_a_whole_frame_in_a_read_message_is_reported_by_name(self):
        schema = altered(0x0817, appended("planted_frame", 'kind = "whole_frame"'))
        code, lines, summary = check(0x0817, schema=schema)
        self.assertEqual(len(lines), 1, summary)
        self.assertIn("NOT COMPARED 0x0817 spell_threshold_index", lines[0])
        self.assertIn("field planted_frame:", lines[0])

    def test_a_union_kind_the_schema_lacks_is_reported(self):
        # the /who search's kind 5, the guild: the client's writer 0x140c1ed80 writes it
        without = altered("who_term", lambda rows: [row for row in rows if "tag = 5," not in row])
        self.assert_differs(0x0959, without, "field terms[0]:", "kind 5", "who_term")

    def test_draft_takes_a_layout_that_changes_at_its_first_number(self):
        # the readers of 0x76, 0x3dc and 0x775 take 32 bits where that number is 0, and another layout where it is 1
        done = run_planted("""
sys.exit(max(message_layout.main(["message_layout.py", "draft", each]) for each in ("0x76", "0x3dc", "0x775")))
""")
        self.assertEqual(done.returncode, 0, done.stderr[-2000:])
        self.assertEqual(done.stdout.count('{ name = "field_1", kind = "unsigned", bits = 32,'), 3, done.stdout)
        self.assertEqual(done.stdout.count("# when field_1 is 1 the layout changes from at or before field_1"), 3, done.stdout)

    def test_a_draft_that_crashes_names_its_message(self):
        done = run_planted("""
def fail(*args):
    raise KeyError(0)

message_layout.find_parts = fail
sys.exit(message_layout.main(["message_layout.py", "draft", "0x0817"]))
""")
        for words in ("drafting message 0x0817 failed", "Traceback", "KeyError"):
            self.assertIn(words, done.stderr)

    def test_a_reader_that_faults_fails_the_check(self):
        done = run_planted("""
class Planted(message_layout.Reading):
    def __init__(self, image):
        super().__init__(image)
        def fail(machine):
            raise client_oracle.Fault("planted")
        self.oracle.machine.hook(self.oracle.table[0x0817].reader, fail)

message_layout.Reading = Planted
sys.exit(message_layout.main(["message_layout.py", "check", "0x0817", "0x0252"]))
""")
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr[-2000:])
        self.assertIn("FAULT 0x0817", done.stdout)
        self.assertIn("planted", done.stdout)
        self.assertIn("2 messages, 0 differ, 1 faulted, 0 not compared", done.stdout)


if __name__ == "__main__":
    unittest.main()
