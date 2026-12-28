"""Move the character's functions, constants and types out of its rule file, by a rows file.

Run: python3 -I scripts/workflow/move_functions.py ROWS [ROOT]
"""

import sys


def gleam_format(text):
    return text


def main(argv, formatter=gleam_format):
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
