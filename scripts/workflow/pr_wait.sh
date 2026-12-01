#!/usr/bin/env bash
# Waits for pull request N's checks to finish: see scripts/workflow/pr_wait.py.
#
#   scripts/workflow/pr_wait.sh N
exec python3.13 -I "$(dirname "${BASH_SOURCE[0]}")/pr_wait.py" "$@"
