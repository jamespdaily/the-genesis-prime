#!/usr/bin/env python3
"""Refuses an agent's bare `gh issue create` in this repository, so every issue is filed by
`scripts/workflow/card.sh file`, which also puts its card on the project board.

Claude Code runs this before every shell command (PreToolUse, matcher Bash). The command is split
into words the way a shell reads them, so a quoted string or a grep of the words never matches;
`gh issue create` counts when it starts a command, after any `VAR=value` words, in a `;`, `&&`, `||`,
`|` or newline chain. The repository is the one `-R`/`--repo` names, else the one the call's folder's
`origin` remote names; only jamespdaily/the-genesis-prime is refused. card.sh runs `gh issue create`
as its own child, which this hook never sees. Standard library only.
"""

import json
import re
import shlex
import subprocess
import sys
from pathlib import Path

THIS_REPOSITORY = "jamespdaily/the-genesis-prime"
MESSAGE = (
    "File issues here with `scripts/workflow/card.sh file --title T --body-file F --milestone M --parent N "
    "--status STATUS`: a bare `gh issue create` leaves the issue off the project board."
)
OPERATORS = {";", "&&", "||", "|", "&", "|&", "\n", "(", ")"}
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
ORIGIN = re.compile(r"github\.com[:/]([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?)(?:\.git)?/?$")


def commands(text: str) -> list[list[str]]:
    """The command lines of a shell text, each as its words, operators removed."""
    lexer = shlex.shlex(text, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    lines: list[list[str]] = [[]]
    try:
        for word in lexer:
            if word in OPERATORS:
                lines.append([])
            else:
                lines[-1].append(word)
    except ValueError:
        return lines
    return lines


def named_repository(words: list[str]) -> str:
    for position, word in enumerate(words):
        if word in ("-R", "--repo") and position + 1 < len(words):
            return words[position + 1]
        for flag in ("--repo=", "-R="):
            if word.startswith(flag):
                return word[len(flag):]
    return ""


def origin_repository(folder: str) -> str:
    try:
        url = subprocess.run(
            ["git", "-C", folder or ".", "remote", "get-url", "origin"], capture_output=True, text=True, timeout=5
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""
    found = ORIGIN.search(url)
    return found.group(1) if found else ""


def refusal(event: dict) -> str:
    if event.get("tool_name") != "Bash":
        return ""
    command = str((event.get("tool_input") or {}).get("command", ""))
    for words in commands(command):
        while words and ASSIGNMENT.match(words[0]):
            words = words[1:]
        if words[:3] != ["gh", "issue", "create"]:
            continue
        repository = named_repository(words) or origin_repository(str(event.get("cwd") or Path.cwd()))
        if repository.lower() == THIS_REPOSITORY:
            return MESSAGE
    return ""


def main() -> int:
    try:
        event = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    reason = refusal(event)
    if reason:
        print(
            json.dumps(
                {
                    "hookSpecificOutput": {
                        "hookEventName": "PreToolUse",
                        "permissionDecision": "deny",
                        "permissionDecisionReason": reason,
                    }
                }
            )
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
