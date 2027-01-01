"""Tests of scripts/data/client_data.sh's fetch, over a git that hangs, of its key, over a gh that notes each call, and of its unpack: a pack with no terrain part is refused before
anything is unpacked, naming the publishing command; a pack that holds every part gets past
that check. The stamp check after the client part needs a planted client build, which the
setup check's tests plant, so the unpack of the whole pack is not run here."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("client_data.sh")
PARTS = ["client", "tables", "client-files", "world-data", "terrain"]


def plant_pack(folder: Path, parts: list[str]) -> None:
    for part in parts:
        source = folder / f"{part}-source"
        source.mkdir()
        (source / "file").write_text(part)
        archive = folder / f"{part}.tgz.aa"
        subprocess.run(["tar", "-czf", str(archive), "-C", str(source), "."], check=True)


def unpack(pack: Path, home: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["bash", str(SCRIPT), "unpack", str(pack), str(home)], capture_output=True, text=True
    )


# A git that notes each call with the key it was given, hangs for the first HANGS calls, then makes the clone's folder.
GIT = """#!/usr/bin/env bash
key=$(sed -E 's/^ssh -i ([^ ]+) .*/\\1/' <<<"$GIT_SSH_COMMAND")
echo "$key $(cat "$key")" >>"$CALLS"
[ "$(wc -l <"$CALLS")" -gt "$HANGS" ] || exec sleep 60
mkdir "${@: -1}"
"""


def fetch(work: Path, hangs: int, key: str = "a planted key", seconds: int = 1) -> tuple[subprocess.CompletedProcess, list[str]]:
    """The run of a fetch into work/data with SECONDS for each try, and the line of each call of git."""
    calls, tools = work / "calls", work / "bin"
    tools.mkdir()
    calls.touch()
    (tools / "git").write_text(GIT)
    (tools / "git").chmod(0o755)
    done = subprocess.run(
        ["bash", str(SCRIPT), "fetch", "owner/data", str(work / "data")],
        capture_output=True, text=True, timeout=30,
        env={**os.environ, "PATH": "%s:%s" % (tools, os.environ["PATH"]), "CALLS": str(calls), "HANGS": str(hangs),
             "CLIENT_DATA_KEY": key, "GENESIS_CLIENT_DATA_FETCH_SECONDS": str(seconds)})
    return done, calls.read_text().splitlines()


class Fetch(unittest.TestCase):
    def test_a_fetch_that_hangs_is_stopped_and_tried_again(self):
        with tempfile.TemporaryDirectory() as work:
            # The second try must end inside its time: on a busy computer the planted git took over 1 s.
            done, calls = fetch(Path(work), hangs=1, seconds=5)
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual(len(calls), 2)
            self.assertIn("try 1 of 3", done.stderr)
            self.assertTrue((Path(work) / "data").is_dir())

    def test_a_fetch_that_never_answers_fails_after_three_tries_and_leaves_no_key(self):
        with tempfile.TemporaryDirectory() as work:
            done, calls = fetch(Path(work), hangs=9)
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("owner/data could not be fetched", done.stderr)
            self.assertEqual(len(calls), 3)
            path, key = calls[0].split(" ", 1)
            self.assertEqual(key, "a planted key")
            self.assertFalse(Path(path).exists(), "the key is removed with its folder")
            self.assertNotIn(key, done.stdout + done.stderr)

    def test_a_fetch_without_a_key_is_refused(self):
        with tempfile.TemporaryDirectory() as work:
            done, calls = fetch(Path(work), hangs=0, key="")
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("CLIENT_DATA_KEY", done.stderr)
            self.assertEqual(calls, [])


# A gh that notes each call and answers the two lists with KEYS and SECRETS.
GH = """#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$1 $2" in
  "api repos/owner/data/keys") printf '%s' "$KEYS" ;;
  "secret list") printf '%s' "$SECRETS" ;;
esac
"""


def key_writes(keys: str, secrets: str) -> list[str]:
    """The writes the `key` command asks of gh, where the data repository holds the deploy keys KEYS (their ids) and
    the code repository the secrets SECRETS (their names)."""
    with tempfile.TemporaryDirectory() as work:
        calls, tools = Path(work) / "calls", Path(work) / "bin"
        tools.mkdir()
        calls.touch()
        (tools / "gh").write_text(GH)
        (tools / "gh").chmod(0o755)
        subprocess.run(
            ["bash", str(SCRIPT), "key", "owner/code", "owner/data"], check=True, capture_output=True, timeout=30,
            env={**os.environ, "PATH": "%s:%s" % (tools, os.environ["PATH"]), "CALLS": str(calls),
                 "KEYS": keys, "SECRETS": secrets})
        kinds = ["repo deploy-key add", "secret set CLIENT_DATA_KEY", "api -X DELETE repos/owner/data/keys/7",
                 "api -X DELETE repos/owner/data/keys/8"]
        return [kind for line in calls.read_text().splitlines() for kind in kinds if line.startswith(kind)]


class Key(unittest.TestCase):
    MADE = ["repo deploy-key add", "secret set CLIENT_DATA_KEY"]

    def test_a_key_with_its_secret_is_kept(self):
        self.assertEqual(key_writes("7\n", "OTHER\nCLIENT_DATA_KEY\n"), [])

    def test_a_missing_key_is_made_with_its_secret(self):
        self.assertEqual(key_writes("", "CLIENT_DATA_KEY\n"), self.MADE)

    def test_a_key_whose_secret_is_missing_is_replaced(self):
        self.assertEqual(key_writes("7\n", "CLIENT_DATA_KEY_OLD\n"),
                         self.MADE + ["api -X DELETE repos/owner/data/keys/7"])

    def test_two_keys_are_replaced_by_one_since_the_secret_names_neither(self):
        self.assertEqual(key_writes("7\n8\n", "CLIENT_DATA_KEY\n"), self.MADE + [
            "api -X DELETE repos/owner/data/keys/7", "api -X DELETE repos/owner/data/keys/8"])


class UnpackTerrain(unittest.TestCase):
    def test_a_pack_without_the_terrain_part_is_refused_before_anything_is_unpacked(self):
        with tempfile.TemporaryDirectory() as work:
            pack, home = Path(work) / "pack", Path(work) / "home"
            pack.mkdir()
            home.mkdir()
            plant_pack(pack, [part for part in PARTS if part != "terrain"])
            done = unpack(pack, home)
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("no terrain part", done.stderr)
            self.assertIn("scripts/data/client_data.sh publish", done.stderr)
            self.assertEqual(list(home.iterdir()), [], "nothing was unpacked")

    def test_a_pack_with_every_part_gets_past_the_part_check(self):
        with tempfile.TemporaryDirectory() as work:
            pack, home = Path(work) / "pack", Path(work) / "home"
            pack.mkdir()
            home.mkdir()
            plant_pack(pack, PARTS)
            done = unpack(pack, home)
            self.assertNotIn("part:", done.stderr, "no part is reported missing")
            self.assertTrue((home / ".genesis-prime" / "client" / "file").is_file())


if __name__ == "__main__":
    unittest.main()
