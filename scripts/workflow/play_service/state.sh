#!/usr/bin/env bash
# Reports the play service, the play database, the updater and the live lock as one
# read: one `key=value` line for each fact, on standard output. It only reads: it
# starts, stops and makes nothing, never calls machine_up, never reads env.sh (so it
# needs no password and prints none), and writes no file of the service's.
#
# A line is `KEY=VALUE`: the key ends at the first `=` and the value is the rest of the
# line, which may hold `=` itself (updater_last_line, live_lock_folder, any _reason).
#
#   machine=up|down|unreadable            `podman info` answered, failed (a closed machine
#                                          exits 125, measured; 1 is a guess), or could not
#                                          be read; with the machine down or unreadable the
#                                          lines for the containers and the connections are
#                                          left out
#   server=running|stopping|exited|created|missing|unreadable
#                                          the server container's State.Status as Podman
#                                          words it (any other word is passed on as it is),
#                                          or missing when there is none
#   server_revision=, server_address=      the container's genesis.revision and
#                                          genesis.address labels, when it exists and they
#                                          could be read; when they could not,
#                                          server_labels=unreadable and server_labels_reason=
#                                          stand in their place
#   database=...                           the same for the Postgres container
#   database_ready=yes|no|unreadable       pg_isready's answer; no without asking when the
#                                          container is not running
#   game_connections=N|unreadable          the established connections on the game port
#   held=yes|no                            stop.sh --hold's file
#   update_lock=free|run|ownerless|gone    update.sh's lock: free (no folder), run (its owner
#                                          runs), ownerless (no owner file, under a minute
#                                          old: its taker is still writing it), gone (its
#                                          owner is gone, or no owner file over a minute: the
#                                          next update takes it over)
#   update_lock_pid=                       the owner's process id (the first line of the
#                                          owner file), when the lock names one
#   live_lock=free|client|run|ownerless|gone
#                                          the live lock: client or run is a live owner of
#                                          that kind (anything but client counts as run, as
#                                          live_lock.sh's lock_refuse does); ownerless and
#                                          gone as for the update lock, and gone also for an
#                                          owner that is not the process the record names
#   live_lock_kind=, live_lock_pid=, live_lock_folder=
#                                          the owner record's fields, each when it holds one
#   updater_last_line=                     the last line of the updater's log, empty when
#                                          there is no log
#   health=read|missing|unreadable         the health report the play server writes
#                                          (health.rec in its sitting folder), from the
#                                          newest folder $home/sittings/*-play-* by name
#                                          (the rule game_connection_open uses): read, or
#                                          missing when there is no such folder or it has no
#                                          health.rec (an older folder's file is never read
#                                          in its place), or unreadable; the Podman machine
#                                          is not asked, so the lines are printed with it down
#   health_folder=                         the name of that folder, when there is one
#   health_hex=                            with health=read: the file's first 4096 bytes as
#                                          lowercase hex, two digits a byte, empty for an
#                                          empty file. Hex because the record's reader needs
#                                          the whole text, final newline and trailing bytes
#                                          included, and a line of this contract cannot carry
#                                          them; the script does not judge the record
#
# A fact that could not be read prints `KEY=unreadable` and `KEY_reason=WHY` (one line
# of words); the other facts are still printed. The script ends 0 whenever it printed.
#
# Every call that can hang (podman, lsof: a Podman machine that is stopping holds a
# call open) runs under its own bound and is ended at it, so a hung call leaves no
# process behind, also when this script is ended meanwhile. The whole read has one
# budget, so the calls together stay under the runner's 15 s deadline: a call gets the
# smaller of its bound and what is left of the budget, and once the budget is used up
# the calls that remain are not made and print unreadable. Bounds and budget are in
# tenths of a second so a test can set them small; they are counted in looks of 0.05 s,
# so under load a call can end a little after its bound; a test sets
# GENESIS_PLAY_LOOK_COMMAND to a command that is run as `COMMAND PID` for each look in
# place of the 0.05 s wait, so what a bound or the budget decides does not depend on
# the machine's speed. The calls that read local files and the process table (ps, sed,
# find, cat, tail) are not bounded. A read ended by SIGKILL leaves its scratch folder
# under $TMPDIR (play-service-state.*) behind.
#
# bash 3.2 (the /bin/bash launchd runs) and later; the lib.sh note on `${x:?word}` holds.
#
# Usage: state.sh
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

# The longest a podman or lsof call may run: 3 s, a guess (one call took 0.09 to 0.17 s
# at a load average of 3.9).
bound_tenths=${GENESIS_PLAY_COMMAND_BOUND_TENTHS:-30}

# The longest the calls of one read may run together: 10 s, a guess under the runner's
# 15 s deadline, which is also a guess.
budget_tenths=${GENESIS_PLAY_READ_BUDGET_TENTHS:-100}

# What a look waits with: empty for the 0.05 s wait, or a test's command (see above).
look_command=${GENESIS_PLAY_LOOK_COMMAND:-}

scratch=$(mktemp -d "${TMPDIR:-/tmp}/play-service-state.XXXXXX") || exit 1
echo 0 >"$scratch/used"
trap 'rm -rf "$scratch"' EXIT
trap 'exit 143' HUP INT TERM

# bounded COMMAND ARGUMENT...: runs the command, prints its standard output and returns
# its status; its standard error is kept in $scratch/error. A command still running after
# its allowance (the bound, or what is left of the budget if that is less) is ended and
# the status is 124; with the budget used up it is not run, and $scratch/exhausted says
# so. The allowance is kept in $scratch/allowed and the looks used so far in
# $scratch/used (counts of looks, twenty to a second, in files because each call runs in
# a subshell). The waiting is done by a shell of its own that looks twenty times a
# second, so it goes on and ends the command even when this script is ended.
bounded() {
  (
    used=$(cat "$scratch/used")
    allowed=$((bound_tenths * 2))
    if [ "$((budget_tenths * 2 - used))" -lt "$allowed" ]; then
      allowed=$((budget_tenths * 2 - used))
    fi
    echo "$allowed" >"$scratch/allowed"
    if [ "$allowed" -le 0 ]; then
      : >"$scratch/exhausted"
      exit 124
    fi
    waited=0
    command "$@" >"$scratch/output" 2>"$scratch/error" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      if [ "$waited" -ge "$allowed" ]; then
        kill -9 "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
        echo "$((used + waited))" >"$scratch/used"
        exit 124
      fi
      if [ -n "$look_command" ]; then "$look_command" "$pid"; else sleep 0.05; fi
      waited=$((waited + 1))
    done
    wait "$pid"
    status=$?
    echo "$((used + waited))" >"$scratch/used"
    cat "$scratch/output"
    exit "$status"
  )
}

# The calls of lib.sh's functions go through bounded.
podman() { bounded podman "$@"; }
lsof() { bounded lsof "$@"; }

# seconds_text TENTHS: a count of tenths of a second as seconds, one decimal.
seconds_text() { printf '%s.%s s' "$(($1 / 10))" "$(($1 % 10))"; }

# failure_reason COMMAND STATUS: why the call just made failed, in one line.
failure_reason() {
  local detail allowed_tenths
  if [ "$2" -eq 124 ]; then
    allowed_tenths=$(($(cat "$scratch/allowed") / 2))
    if [ -e "$scratch/exhausted" ]; then
      printf "not asked: the read's %s budget was used up" "$(seconds_text "$budget_tenths")"
    elif [ "$allowed_tenths" -lt "$bound_tenths" ]; then
      printf "timed out: the read's %s budget ran out" "$(seconds_text "$budget_tenths")"
    else
      printf 'timed out at its %s bound' "$(seconds_text "$bound_tenths")"
    fi
    return 0
  fi
  detail=$(head -n 1 "$scratch/error" 2>/dev/null | tr -d '\r')
  printf '%s exited with status %s' "$1" "$2"
  if [ -n "$detail" ]; then printf ': %s' "$detail"; fi
}

# unreadable KEY WHY: the lines of a fact that could not be read.
unreadable() { printf '%s=unreadable\n%s_reason=%s\n' "$1" "$1" "$2"; }

# container_report PREFIX NAME: prints the container's status line; sets container_word
# to the status, or to missing or unreadable.
container_word=
container_report() {
  local word code=0
  word=$(container_status "$2") || code=$?
  case "$code" in
    0) container_word=$word ;;
    1) container_word=missing ;;
    *)
      container_word=unreadable
      unreadable "$1" "$(failure_reason podman "$code")"
      return 0
      ;;
  esac
  printf '%s=%s\n' "$1" "$container_word"
}

machine_report() {
  local code=0
  machine_running || code=$?
  case "$code" in
    0) echo machine=up ;;
    1 | 125) echo machine=down ;;
    *)
      unreadable machine "$(failure_reason podman "$code")"
      return 1
      ;;
  esac
  [ "$code" -eq 0 ]
}

server_report() {
  local labels code=0 revision address
  container_report server "$server_container"
  case "$container_word" in
    missing | unreadable) return 0 ;;
  esac
  labels=$(server_labels) || code=$?
  if [ "$code" -ne 0 ]; then
    unreadable server_labels "$(failure_reason podman "$code")"
    return 0
  fi
  read -r revision address _ <<<"$labels"
  printf 'server_revision=%s\nserver_address=%s\n' "${revision:-}" "${address:-}"
}

database_report() {
  local code=0
  container_report database "$postgres_container"
  case "$container_word" in
    running)
      postgres_ready || code=$?
      case "$code" in
        0) echo database_ready=yes ;;
        1 | 2 | 3) echo database_ready=no ;;
        *) unreadable database_ready "$(failure_reason podman "$code")" ;;
      esac
      ;;
    unreadable) unreadable database_ready "the database container could not be read" ;;
    *) echo database_ready=no ;;
  esac
}

connections_report() {
  local code=0 lines
  lines=$(lsof -nP "-iTCP:$game_port" -sTCP:ESTABLISHED) || code=$?
  case "$code" in
    0 | 1)
      if [ "$code" -eq 1 ] && [ -s "$scratch/error" ]; then
        unreadable game_connections "$(failure_reason lsof "$code")"
      else
        printf 'game_connections=%s\n' "$(printf '%s\n' "$lines" | awk '$1 != "COMMAND" && NF { count++ } END { print count + 0 }')"
      fi
      ;;
    *) unreadable game_connections "$(failure_reason lsof "$code")" ;;
  esac
}

update_lock_report() {
  local owner
  if [ ! -d "$update_lock" ]; then
    echo update_lock=free
    return 0
  fi
  owner=$(update_lock_owner)
  if [ -z "$owner" ] && [ ! -d "$update_lock" ]; then
    echo update_lock=free
    return 0
  fi
  if update_lock_is_stale; then
    echo update_lock=gone
  elif [ -n "$owner" ]; then
    echo update_lock=run
  else
    echo update_lock=ownerless
  fi
  if [ -n "$owner" ]; then printf 'update_lock_pid=%s\n' "$(printf '%s\n' "$owner" | head -n 1)"; fi
}

live_lock_report() {
  local pid kind folder
  if ! live_lock_held; then
    echo live_lock=free
    return 0
  fi
  pid=$(lock_field pid)
  kind=$(lock_field kind)
  folder=$(lock_field folder)
  if [ -z "$pid" ]; then
    if ! live_lock_held; then
      echo live_lock=free
      return 0
    fi
    if older_than_a_minute "$home/live.lock"; then echo live_lock=gone; else echo live_lock=ownerless; fi
  elif lock_owner_running; then
    if [ "$kind" = client ]; then echo live_lock=client; else echo live_lock=run; fi
  else
    echo live_lock=gone
  fi
  if [ -n "$kind" ]; then printf 'live_lock_kind=%s\n' "$kind"; fi
  if [ -n "$pid" ]; then printf 'live_lock_pid=%s\n' "$pid"; fi
  if [ -n "$folder" ]; then printf 'live_lock_folder=%s\n' "$folder"; fi
}

# health_report: the health lines (see the header). The file is copied out first so that
# a failed read is told from an empty file by head's own status.
health_report() {
  local folder name
  folder=$(find "$home/sittings" -maxdepth 1 -type d -name '*-play-*' 2>/dev/null | sort | tail -n 1)
  if [ -z "$folder" ]; then
    printf 'health=missing\nhealth_reason=no play sitting folder\n'
    return 0
  fi
  name=${folder##*/}
  printf 'health_folder=%s\n' "$name"
  if [ ! -e "$folder/health.rec" ]; then
    printf 'health=missing\nhealth_reason=no health.rec in %s\n' "$name"
  elif head -c 4096 "$folder/health.rec" >"$scratch/health" 2>/dev/null; then
    printf 'health=read\nhealth_hex=%s\n' "$(od -An -v -tx1 <"$scratch/health" | tr -d ' \n')"
  else
    unreadable health "health.rec in $name could not be read"
  fi
}

if machine_report; then
  server_report
  database_report
  connections_report
fi
if [ -e "$state/held" ]; then echo held=yes; else echo held=no; fi
update_lock_report
live_lock_report
health_report
printf 'updater_last_line=%s\n' "$(tail -n 1 "$log_file" 2>/dev/null | tr -d '\r')"
exit 0
