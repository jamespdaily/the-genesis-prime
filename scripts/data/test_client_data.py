"""Tests of scripts/data/client_data.sh's unpack: a pack with no terrain part is refused before
anything is unpacked, naming the publishing command; a pack that holds every part gets past
that check. The stamp check after the client part needs a planted client build, which the
setup check's tests plant, so the unpack of the whole pack is not run here."""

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
