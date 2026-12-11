"""Tests of how session.sh's shell lines behave under the oldest bash it may meet.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'
"""

import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent


class EquipFlagTest(unittest.TestCase):
    def test_session_runs_its_report_lines_with_no_equip_flag_under_the_macos_system_bash(self):
        # macOS ships bash 3.2, where "${array[@]}" of an empty array is an unbound variable under
        # set -u; a session with no --equip leaves equip_flag empty, so every default session would stop.
        lines = [
            line.strip() for line in (SCRIPTS / "session.sh").read_text(encoding="utf-8").splitlines()
            if "equip_flag[@]" in line
        ]
        self.assertEqual(len(lines), 3, lines)
        for given in ("", "--equip"):
            for line in lines:
                with self.subTest(equip_flag=given, line=line), tempfile.TemporaryDirectory() as folder:
                    stub = Path(folder) / "report.sh"
                    stub.write_text('#!/bin/sh\necho "$@"\n', encoding="utf-8")
                    stub.chmod(0o755)
                    # The verdict's stub prints its arguments after the script's own name.
                    Path(folder, "session_verdict.py").write_text(
                        "import sys\nprint(*sys.argv[1:])\n", encoding="utf-8")
                    # report_in and verdict are function definitions: each is defined by the line and run after it.
                    run_it = {"report_in()": "; report_in", "verdict()": "; verdict"}.get(line.split(" ")[0], "")
                    script = f"set -euo pipefail; scripts={folder}; folder={folder}; equip_flag=({given}); {line}{run_it}"
                    done = subprocess.run(
                        ["/bin/bash", "-c", script], capture_output=True, text=True, check=False, timeout=30,
                    )
                    self.assertEqual(done.returncode, 0, done.stderr)
                    if not run_it:
                        self.assertEqual(done.stdout.split(), ["install", *given.split()])
                    if run_it == "; verdict":
                        self.assertEqual(done.stdout.split(), [*given.split(), folder])


if __name__ == "__main__":
    unittest.main()
