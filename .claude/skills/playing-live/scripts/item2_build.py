"""The Item2 build an equip sitting's answers are for.

    python3 -I item2_build.py pc <ClientData.index>   prints the build the PC client's archive index carries
    python3 -I item2_build.py mac                     prints the build the Mac's tables are of

The add-on's answers are for the PC client's own data, the build of its Patch\\ClientData.index (the build
the add-on saves as nItem2Build, which the report's install writes from this file), and the server's are for
the Mac's tables, which extract_tables.py writes from an index of TARGET_BUILD only. The verdict refuses a
sitting whose two builds differ, because their answers then compare two sets of rows.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "scripts" / "setup"))
import extract_tables  # noqa: E402


def mac_build():
    """The build of the Mac's tables: the one extract_tables.py refuses any other than."""
    return extract_tables.TARGET_BUILD


def pc_build(index):
    """The build of an archive index's bytes; ValueError, saying why, for bytes that are not an index."""
    build, why = extract_tables.build_of_index(index)
    if build is None:
        raise ValueError(f"ClientData.index is not an archive index: {why}")
    return build


def main(arguments):
    if arguments[1:2] == ["mac"] and len(arguments) == 2:
        print(mac_build())
    elif arguments[1:2] == ["pc"] and len(arguments) == 3:
        try:
            print(pc_build(Path(arguments[2]).read_bytes()))
        except (OSError, ValueError) as error:
            print(f"item2_build: {error}", file=sys.stderr)
            return 1
    else:
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
