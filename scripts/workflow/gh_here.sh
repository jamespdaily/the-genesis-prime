#!/usr/bin/env bash
# Runs `gh` as the login this repository uses, so the login guard (Jim's personal hook) never
# refuses a command for the wrong active login: it takes that login's token from `gh auth
# token` and passes every argument on unchanged.
#
#   scripts/workflow/gh_here.sh issue view 5 --json title
#
# A GH_TOKEN already in the environment is used as it is, and `gh auth token` is not asked.
# When gh holds no token for the login the script stops with a message and runs no `gh`.
set -euo pipefail

login=jamespdaily

if [ -z "${GH_TOKEN:-}" ]; then
  GH_TOKEN=$(gh auth token --user "$login") || { echo "gh_here: gh holds no login for $login" >&2; exit 1; }
fi
export GH_TOKEN
exec gh "$@"
