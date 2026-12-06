#!/usr/bin/env bash
# Stops or starts the play database alone, while the server container is stopped. Prints
# one line, the word "stopped", "not running" or "started" last; at a terminal the log
# lines come before it (lib.sh `log`).
#
# Usage: database.sh stop|start
#
# stop   takes the updater's lock (update.sh's, lib.sh `take_lock`) for the whole stop, so
#        an update run that began before the hold cannot start the database again or replace
#        the server meanwhile, and refuses when another update run or another stop holds
#        it, before it writes anything. (Run by control.sh, which holds the lock for it, it
#        finds the lock lent to it, lib.sh `lock_lent`, and leaves it for control.sh to
#        release.) It then writes the hold, so update.sh, which starts
#        a stopped database within two minutes unless the service is held, leaves it stopped
#        from then on. It refuses unless no live session holds the live lock (a live run
#        keeps a server of its own on a database in this container) and the server
#        container is stopped or there is none (a running server whose database goes loses
#        it), and puts the hold back as it was: a server that is stopping or paused, or that
#        podman could not read, is refused too. Then it runs `podman stop --time 60` on the
#        database and prints "stopped", or prints "not running" when the container was
#        stopped or there is none; a database that is stopping or paused, or that podman
#        could not read, is refused as the server is, and a `podman stop` that fails is
#        reported with its status and puts the hold back as it was. The 60 s wait is a
#        guess: the container's own stop timeout is 10 s, too short for a database that has
#        to checkpoint, and 60 s is what stop.sh gives the server.
# start  does what start.sh does for the database: makes the network and the container when
#        they are not there, starts it, and returns once it accepts connections, then prints
#        "started". It leaves the hold: the server stays stopped, and start.sh, which starts
#        the server, releases it. A start that fails (a podman call, or a database that never
#        accepts connections within the waits) ends with that call's status, 1 for the waits,
#        the reason in the play-service log, and no word.
#
# Exit status 1 with the reason on standard error when stop is refused or fails, 2 for any
# other word.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

# at_rest WORD: whether a container with this condition is stopped or not there.
at_rest() {
  case "$1" in
    missing | exited | created | stopped | initialized) return 0 ;;
  esac
  return 1
}

# Whether the hold stood before stop_database wrote it.
had_hold=0

# refuse WHY: says why on standard error and ends the script; it changes nothing itself.
refuse() {
  echo "database.sh: $1" >&2
  exit 1
}

# put_hold_back: the hold as it was before stop_database wrote it.
put_hold_back() {
  if [ "$had_hold" -eq 0 ]; then rm -f "$state/held"; fi
}

# refuse_stop WHY: puts the hold back as it was, says why on standard error and ends the
# script.
refuse_stop() {
  put_hold_back
  refuse "$1; nothing was stopped"
}

# stop_database: see the header; the updater's lock is taken before anything is written, and
# the hold before the first look at a container.
stop_database() {
  local server database code=0
  mkdir -p "$state"
  take_lock || refuse "an update or another stop runs (process $(update_lock_owner)); nothing was stopped"
  lock_lent || trap 'rm -rf "$update_lock"' EXIT
  if [ -e "$state/held" ]; then had_hold=1; fi
  hold_service
  if live_lock_held; then refuse_stop "a live session holds $home/live.lock"; fi
  server=$(container_condition "$server_container") || code=$?
  [ "$code" -eq 0 ] || refuse_stop "could not say whether the server container runs (podman exited with status $code)"
  at_rest "$server" || refuse_stop "the server container is $server"
  database=$(container_condition "$postgres_container") || code=$?
  [ "$code" -eq 0 ] || refuse_stop "could not say whether the database container runs (podman exited with status $code)"
  if [ "$database" = running ]; then
    podman stop --time 60 "$postgres_container" >/dev/null || code=$?
    if [ "$code" -ne 0 ]; then
      put_hold_back
      refuse "podman could not stop the database (status $code); the hold is as it was"
    fi
    log "$postgres_container stopped"
    echo stopped
  elif at_rest "$database"; then
    echo "not running"
  else
    refuse_stop "the database container is $database"
  fi
}

case "${1:-}" in
  stop) stop_database ;;
  start)
    load_environment
    ensure_postgres
    echo started
    ;;
  *)
    echo "usage: database.sh stop|start" >&2
    exit 2
    ;;
esac
