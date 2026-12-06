#!/usr/bin/env bash
# Stops, starts or restarts the play server or the play database for a person or a page,
# under the updater's lock, so no update run deploys, starts or replaces anything while the
# plan runs.
#
# Usage: control.sh server-stop|server-start|server-restart|database-stop|database-start|database-restart
#
# The plan of each action (each call is a script of this folder):
#   server-stop        stop.sh --hold
#   server-start       start.sh
#   server-restart     stop.sh --hold, then start.sh
#   database-stop      stop.sh --hold when the server container runs, then database.sh stop
#   database-start     database.sh start
#   database-restart   stop.sh --hold when the server container runs, database.sh stop,
#                      database.sh start, and start.sh only when this run stopped the server
# A stop leaves the hold (update.sh then leaves the service alone); start.sh releases it, and
# database.sh start leaves it, so the server stays stopped until its own start.
#
# It takes the update lock (lib.sh `take_lock`: a lock whose owner is gone is taken over) and
# releases it when the plan ends, well or not. It lends the lock to the scripts it calls
# (GENESIS_PLAY_LOCK_OWNER, lib.sh `lock_lent`), because database.sh stop takes the same lock.
# It refuses, changing nothing, while a live update run or another command holds the lock, and
# while a live session holds the live lock: exit status 3, the reason on standard error as the
# last line. A call that fails ends the plan, and its status is this script's. Exit status 2
# for any other word.
#
# The output of the calls goes to control.log in the state folder (each run replaces it), not to
# the caller, so a caller that goes away does not end the plan. A plan that ends well prints
# nothing; one that fails prints the last line of that file on standard error as its last line.
#
# A caller must let it end and must not kill it: a signal to it runs its exit trap, which
# frees the lock while the call it is running goes on, and an update run can then take the
# lock (a stop is safe, its hold stands; a start is not). A caller that must stop waiting
# stops waiting, and leaves the script to finish.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

action=${1:-}
case "$action" in
  server-stop | server-start | server-restart | database-stop | database-start | database-restart) ;;
  *)
    echo "usage: control.sh server-stop|server-start|server-restart|database-stop|database-start|database-restart" >&2
    exit 2
    ;;
esac

# A lock lent to this run by a caller is not this run's to use: it takes its own.
unset GENESIS_PLAY_LOCK_OWNER

# decline WHY: says why on standard error and ends the script with status 3; nothing was done.
decline() {
  echo "control.sh: $1; nothing was done" >&2
  exit 3
}

# Whether this run stopped the server container, for database-restart to start it again.
stopped_server=0

# stop_server_if_running: stops the server with the hold when its container runs. A container
# podman cannot read counts as not running here: database.sh stop then refuses to go on.
stop_server_if_running() {
  if container_running "$server_container"; then
    "$here/stop.sh" --hold || return $?
    stopped_server=1
  fi
}

# plan: the action's calls in order; the first that fails ends it with its status. Run as the
# left side of `||`, where `set -e` does nothing, so each call ends with `|| return $?`.
plan() {
  case "$action" in
    server-stop)
      "$here/stop.sh" --hold || return $?
      ;;
    server-start)
      "$here/start.sh" || return $?
      ;;
    server-restart)
      "$here/stop.sh" --hold || return $?
      "$here/start.sh" || return $?
      ;;
    database-stop)
      stop_server_if_running || return $?
      "$here/database.sh" stop || return $?
      ;;
    database-start)
      "$here/database.sh" start || return $?
      ;;
    database-restart)
      stop_server_if_running || return $?
      "$here/database.sh" stop || return $?
      "$here/database.sh" start || return $?
      if [ "$stopped_server" -eq 1 ]; then
        "$here/start.sh" || return $?
      fi
      ;;
  esac
}

mkdir -p "$state"
take_lock || decline "an update or a command holds the lock (process $(update_lock_owner))"
trap 'rm -rf "$update_lock"' EXIT
if live_lock_held; then decline "a live session holds $home/live.lock"; fi

export GENESIS_PLAY_LOCK_OWNER=$$
# The plan's output goes to a file, so a caller whose output stream has closed cannot cut the plan
# short: stop.sh, start.sh and database.sh each print a progress line, and a write to a closed
# stream ends a script at that line.
plan_log=$state/control.log
status=0
plan >"$plan_log" 2>&1 || status=$?
if [ "$status" -ne 0 ]; then tail -n 1 "$plan_log" >&2 || true; fi
exit "$status"
