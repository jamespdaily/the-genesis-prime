"""Tests of item2_build.py: the one place the Item2 build of the PC's index and of the Mac's tables is read.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'
"""

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

import item2_build

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "scripts" / "setup"))
from test_extract_tables import aidx_index  # noqa: E402


def run(arguments):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = item2_build.main(["item2_build.py", *arguments])
    return status, out.getvalue(), err.getvalue()


class Item2BuildTest(unittest.TestCase):
    def test_the_pc_build_is_the_one_the_archive_index_carries(self):
        for build in (16042, 16043):
            with self.subTest(build=build):
                self.assertEqual(item2_build.pc_build(aidx_index(build=build)), build)

    def test_bytes_that_are_not_an_index_are_refused_with_the_reason(self):
        with self.assertRaisesRegex(ValueError, "ClientData.index is not an archive index: .+"):
            item2_build.pc_build(aidx_index(aidx_signature=0))

    def test_the_command_line_prints_each_build_and_refuses_what_is_not_an_index(self):
        with tempfile.TemporaryDirectory() as folder:
            index, junk = Path(folder, "ClientData.index"), Path(folder, "junk.index")
            index.write_bytes(aidx_index(build=16043))
            junk.write_bytes(b"not an index")
            self.assertEqual(run(["pc", str(index)]), (0, "16043\n", ""))
            status, out, err = run(["pc", str(junk)])
            self.assertEqual((status, out), (1, ""))
            self.assertIn("item2_build: ClientData.index is not an archive index: ", err)
            status, out, err = run(["pc", str(Path(folder, "none"))])
            self.assertEqual((status, out), (1, ""))
        self.assertEqual(run(["mac"]), (0, f"{item2_build.mac_build()}\n", ""))
        self.assertEqual(run([])[0], 2)


if __name__ == "__main__":
    unittest.main()
