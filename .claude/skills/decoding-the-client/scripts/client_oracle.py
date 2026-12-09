"""Stub of the client oracle: the engine comes in the next commit, so every listed test fails here."""

import sys


class Fault(Exception):
    pass


class Machine:
    pass


def classify(hresult: int, bits_read: int, total_bits: int) -> dict:
    raise NotImplementedError("stub")


def main(argv: list[str]) -> int:
    raise NotImplementedError("stub")


if __name__ == "__main__":
    sys.exit(main(sys.argv))
