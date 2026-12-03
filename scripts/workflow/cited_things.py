#!/usr/bin/env python3
"""Stub: the tool is written in the next commit."""

import sys
from typing import NamedTuple


class Citation(NamedTuple):
    file: str
    line: int
    kind: str
    target: str
    open_marked: bool


def citations(file: str, text: str) -> list[Citation]:
    raise NotImplementedError


def problems(cited: list[Citation], tracked: set[str], issue_states: dict[int, str] | None) -> list[str]:
    raise NotImplementedError


def scan(root, tracked: list[str]) -> list[Citation]:
    raise NotImplementedError


def main() -> int:
    raise NotImplementedError


if __name__ == "__main__":
    sys.exit(main())
