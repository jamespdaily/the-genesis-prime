"""Compares every message of schema.toml with what the client's own reader or writer does, and drafts the rows of a
message the schema does not hold.
"""

import sys


def main(argv):
    print("message_layout: not built", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
