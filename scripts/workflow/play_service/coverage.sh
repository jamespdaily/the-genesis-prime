#!/usr/bin/env bash
# The coverage tool's door for the dashboard: the key of this checkout, and a run of the tool
# against the play database.
#
# Usage: coverage.sh key | run
#
#   key   prints one line, `commit=COMMIT changes=none` when no tracked file differs from the
#         commit, else `changes=HASH`: git's hash of `git diff HEAD` (the staged and the unstaged
#         changes of the tracked files, binary files included). The same commit and the same
#         edits give the same line. An untracked file is in no hash: a new file the tool would
#         read does not change the key. The checkout is the one this script is in. Status 1,
#         with the reason on standard error, when that folder is not a git checkout.
#   run   runs `gleam run -m tools/coverage` in this checkout with the play database's five
#         variables: PGHOST, PGPORT (5434, or GENESIS_PLAY_PGPORT of env.sh), PGUSER, PGDATABASE
#         and PGPASSWORD (GENESIS_PLAY_PGPASSWORD of env.sh). It prints what the tool prints,
#         standard error included, and ends with the tool's status; no value of env.sh is
#         printed. Status 1 and a reason naming env.sh, and no tool started, when the password is
#         missing or empty (the reason is printed on every run, not once as `refuse` does, because
#         a page reads it on each run).
#
# `run` needs an open standard input: it is the script's lifeline. The tool runs in a process
# group of its own, and the script ends the whole group (SIGTERM, SIGKILL after one second) when
#   - the script is sent TERM, INT or HUP (status 143, 130 or 129), or
#   - its standard input reaches the end (status 143): the owner of the port that runs it is
#     gone, which closes the pipe, and no signal reaches the script then, or
#   - the tool ends by itself, to sweep what it left running (its own status is the script's).
# The script ends only when the group is empty (for up to 1.5 seconds after the TERM), so a
# caller that waits for the script has nothing left behind. A process of the group that is still
# there after that is left running. A script run with standard input at the end already
# (`< /dev/null`) ends the tool at once.
#
# Gaps: the key holds the commit and the hash of `git diff HEAD` only, so an untracked file, the
# client's tables folder and the play database's rows are in no key. A process the tool starts in
# a group of its own (a new session) is not in the tool's group, and stays alive when the group is
# ended. A script ended by SIGKILL cannot clean up; the watcher it started ends the tool's group
# when the input closes (the same SIGTERM, then SIGKILL), unless the owner of the input holds it
# open for good.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"
checkout=$(cd "$here/../../.." && pwd -P)
# The process ids of the tool (and of its group) and of the watcher of standard input, once
# started: `finish` ends what exists.
tool=
watcher=

key() {
  local commit hash empty
  commit=$(git -C "$checkout" rev-parse --verify --quiet 'HEAD^{commit}' 2>/dev/null) || {
    echo "coverage.sh: $checkout is not a git checkout (or holds no commit)" >&2
    exit 1
  }
  hash=$(git -C "$checkout" diff HEAD --binary --no-ext-diff --no-textconv --no-renames --no-color | git -C "$checkout" hash-object --stdin)
  empty=$(git -C "$checkout" hash-object --stdin </dev/null)
  if [ "$hash" = "$empty" ]; then
    echo "commit=$commit changes=none"
  else
    echo "commit=$commit changes=$hash"
  fi
}

# end_tool: ends every process of the tool's group: SIGTERM, then SIGKILL one second later, and
# waits until the group is empty (at most 1.5 seconds after the SIGTERM, then gives up).
end_tool() {
  local tries=0
  [ -n "$tool" ] || return 0
  kill -TERM -- "-$tool" 2>/dev/null || return 0
  while kill -0 -- "-$tool" 2>/dev/null && [ "$tries" -lt 15 ]; do
    if [ "$tries" -eq 10 ]; then
      kill -KILL -- "-$tool" 2>/dev/null || true
    fi
    sleep 0.1
    tries=$((tries + 1))
  done
}

# finish STATUS: ends the tool's group and the watcher of standard input, then the script.
finish() {
  trap '' TERM INT HUP
  exec 2>/dev/null # bash would report the jobs it ends ("Killed: 9") in the output
  end_tool
  if [ -n "$watcher" ]; then
    kill -KILL "$watcher" 2>/dev/null || true
    { wait "$watcher"; } 2>/dev/null || true
  fi
  exit "$1"
}

run() {
  local status=0 main=$$ pending=
  read_environment_file
  if [ -z "${GENESIS_PLAY_PGPASSWORD:-}" ]; then
    echo "coverage.sh: set GENESIS_PLAY_PGPASSWORD (the password of the play Postgres) in $home/env.sh; scripts/workflow/play_service/install.sh makes it" >&2
    exit 1
  fi
  export PGHOST=127.0.0.1 PGPORT="${GENESIS_PLAY_PGPORT:-$postgres_port}" PGUSER=postgres PGDATABASE="$play_database" PGPASSWORD="$GENESIS_PLAY_PGPASSWORD"

  # The tool is a background job under job control, so it is the leader of a group of its own,
  # which `kill -- -PID` reaches whole. Its standard input is empty: the script's own is the
  # lifeline, read by the watcher.
  # While the tool and the watcher are started there is no process id to end yet, so a signal is
  # recorded, and acted on once both exist (`trap ''` would be inherited: the tool would ignore
  # the group's TERM).
  trap 'pending=143' TERM
  trap 'pending=130' INT
  trap 'pending=129' HUP
  exec 3<&0
  cd "$checkout"
  set -m
  gleam run -m tools/coverage </dev/null 2>&1 3<&- &
  tool=$!
  set +m

  # A background command gets /dev/null for input unless it is redirected (bash 3.2), so the
  # watcher reads the saved copy. At the end of the input it signals the script first, so that
  # the script ends with status 143, not with the tool's, then ends the tool's group itself
  # (the script may be gone, killed with SIGKILL).
  (
    while read -r _; do :; done
    kill -TERM "$main" 2>/dev/null || true
    end_tool
  ) <&3 &
  watcher=$!
  exec 3<&-
  trap 'finish 143' TERM
  trap 'finish 130' INT
  trap 'finish 129' HUP
  [ -z "$pending" ] || finish "$pending"

  { wait "$tool"; } 2>/dev/null || status=$?
  finish "$status"
}

case "${1:-}" in
  key) key ;;
  run) run ;;
  *)
    echo "usage: coverage.sh key|run" >&2
    exit 2
    ;;
esac
