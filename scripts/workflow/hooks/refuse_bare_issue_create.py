#!/usr/bin/env python3
"""Refuses a bare `gh issue create` in this repository; scripts/workflow/card.sh file is the way to file an issue."""

import json
import sys


def refusal(event: dict) -> str:
    return "refused"


def main() -> int:
    event = json.load(sys.stdin)
    reason = refusal(event)
    if reason:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                                 "permissionDecisionReason": reason}}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
