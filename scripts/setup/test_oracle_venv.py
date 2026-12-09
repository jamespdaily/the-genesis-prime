"""The oracle's Python venv: scripts/setup/oracle-requirements.txt pins unicorn by hash, and
scripts/setup/oracle_venv.sh builds $GENESIS_HOME/oracle-venv from it.

Expected values and their sources:
- unicorn 2.1.4: the version Jim approved on the issue (Decisions, 2026-12-08).
- The two hashes: `shasum -a 256` of the two wheels downloaded from PyPI for that version,
  unicorn-2.1.4-cp37-abi3-macosx_11_0_arm64.whl (12,142,730 bytes) and
  unicorn-2.1.4-cp37-abi3-manylinux_2_17_x86_64.manylinux2014_x86_64.whl (16,436,886 bytes);
  both equal PyPI's published sha256.
- pip's flags: `--require-hashes` refuses any file whose hash is not listed, `--only-binary=:all:`
  builds nothing from source, `--no-deps` installs nothing the file does not name.
- `-m venv --clear DIR`: the venv module's own documented behaviour, "delete the contents of the
  environment directory if it already exists, before environment creation"; without it the
  directory's other files stay. The planted python3.13 below does the same.

The script's tests run it with a planted python3.13 that records each call and makes a venv python
that records its own, so no test downloads or installs anything. That pip can download the wheels
is the live check's and the CI run's.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_oracle_venv.py'
"""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "oracle_venv.sh"
REQUIREMENTS = HERE / "oracle-requirements.txt"

PINNED_REQUIREMENT = "unicorn==2.1.4"
WHEEL_HASHES = {
    "d6c93e0f60328d8f4a1792af3f834137a28050fcc2305f2ec01efe8558a9844e",  # macOS arm64
    "9d6e6dea140560de4ebd8446661f7ef84a357d428c14a3ef09dacd306ec8c239",  # Linux x86_64
}

RECORDER = """#!/bin/sh
echo "{name} $*" >> "{calls}"
"""
PLANTED_PYTHON = RECORDER + """if [ "$1 $2" = "-m venv" ]; then
  for last in "$@"; do :; done
  for each in "$@"; do [ "$each" = --clear ] && /bin/rm -rf "$last"; done
  /bin/mkdir -p "$last/bin"
  /bin/cp "{venv_python}" "$last/bin/python"
fi
"""


class RequirementsFileTest(unittest.TestCase):
    def test_the_requirements_file_pins_unicorn_2_1_4_with_a_sha256_for_each_platform_wheel(self):
        lines = [line for line in REQUIREMENTS.read_text().splitlines() if not line.lstrip().startswith("#")]
        words = "\n".join(lines).replace("\\\n", " ").split()
        self.assertEqual(words[:1], [PINNED_REQUIREMENT], "one requirement: unicorn pinned to 2.1.4")
        hashes = words[1:]
        for each in hashes:
            self.assertRegex(each, r"^--hash=sha256:[0-9a-f]{64}$", "nothing but hashes follows the requirement")
        self.assertGreaterEqual(len(hashes), 2)
        self.assertLessEqual(WHEEL_HASHES, {each.split(":", 1)[1] for each in hashes},
                             "the hash of the macOS arm64 wheel and of the Linux x86_64 wheel")


class ScriptTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-oracle-venv-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.home = self.root / "home"
        self.calls = self.root / "calls"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        # The only tool the script may use besides the shell's own and python3.13.
        (self.bin / "dirname").symlink_to(shutil.which("dirname"))

    def plant_python(self):
        venv_python = self.root / "venv_python"
        venv_python.write_text(RECORDER.format(name="$0", calls=self.calls))
        venv_python.chmod(0o755)
        python = self.bin / "python3.13"
        python.write_text(PLANTED_PYTHON.format(name="python3.13", calls=self.calls, venv_python=venv_python))
        python.chmod(0o755)

    def run_script(self, script: Path = SCRIPT, **environment) -> subprocess.CompletedProcess:
        variables = {"PATH": str(self.bin), "HOME": str(self.root), "GENESIS_HOME": str(self.home), **environment}
        variables = {name: value for name, value in variables.items() if value is not None}
        return subprocess.run([str(script)], env=variables, capture_output=True, text=True)

    def recorded(self) -> list[str]:
        return self.calls.read_text().splitlines() if self.calls.exists() else []

    def test_the_script_makes_the_venv_then_installs_only_from_the_file_with_hashes_required(self):
        self.plant_python()
        venv = self.home / "oracle-venv"
        expected = [
            "python3.13 -m venv --clear %s" % venv,
            "%s -m pip install --require-hashes --only-binary=:all: --no-deps -r %s" % (venv / "bin" / "python", REQUIREMENTS),
        ]
        with self.subTest("GENESIS_HOME set"):
            done = self.run_script()
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual(self.recorded(), expected)
        with self.subTest("GENESIS_HOME unset: the default folder environment.sh names"):
            self.calls.unlink(missing_ok=True)
            home_default = self.root / ".genesis-prime" / "oracle-venv"
            done = self.run_script(GENESIS_HOME=None)
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual(self.recorded(), [line.replace(str(venv), str(home_default)) for line in expected])
        with self.subTest("no python3.13 on PATH"):
            (self.bin / "python3.13").unlink(missing_ok=True)
            self.calls.unlink(missing_ok=True)
            done = self.run_script()
            self.assertEqual(done.returncode, 1)
            self.assertIn("python3.13", done.stderr)
            self.assertEqual(self.recorded(), [], "nothing ran")
        with self.subTest("the requirements file is missing"):
            self.plant_python()
            alone = self.root / "alone"
            alone.mkdir()
            shutil.copy(SCRIPT, alone / SCRIPT.name)
            done = self.run_script(alone / SCRIPT.name)
            self.assertEqual(done.returncode, 1)
            self.assertIn("oracle-requirements.txt", done.stderr)
            self.assertEqual(self.recorded(), [], "nothing ran")

    def test_a_venv_that_holds_another_unicorn_is_made_again_not_patched(self):
        self.plant_python()
        old = self.home / "oracle-venv"
        (old / "bin").mkdir(parents=True)
        (old / "bin" / "python").write_text("#!/bin/sh\necho 2.0.0\n")
        (old / "bin" / "python").chmod(0o755)
        (old / "marker").write_text("left by the old venv\n")
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertFalse((old / "marker").exists(), "what the old venv held is gone")
        self.assertNotIn("2.0.0", (old / "bin" / "python").read_text(), "its python is the new venv's")
        self.assertEqual(len(self.recorded()), 2, "the venv made again, then the install into it")
        self.assertIn("--clear", self.recorded()[0])


if __name__ == "__main__":
    unittest.main()
