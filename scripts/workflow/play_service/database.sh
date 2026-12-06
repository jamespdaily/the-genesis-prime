#!/usr/bin/env bash
# Stops or starts the play database alone, while the server container is stopped. Prints
# one word, and nothing else on standard output.
#
# Usage: database.sh stop|start
#
# stop   writes the hold first, so update.sh, which starts a stopped database within two
#        minutes unless the service is held, leaves it stopped. It then refuses unless the
#        server container is stopped or there is none (a running server whose database goes
#        loses it), and puts the hold back as it was: a server that is stopping or paused,
#        or that podman could not read, is refused too. Then it runs `podman stop --time 60`
#        on the database and prints "stopped", or prints "not running" when the container
#        was stopped or there is none; a database that is stopping or paused, or that podman
#        could not read, is refused as the server is. The 60 s wait is a guess: the
#        container's own stop timeout is 10 s, too short for a database that has to
#        checkpoint, and 60 s is what stop.sh gives the server.
# start  does what start.sh does for the database: makes the network and the container when
#        they are not there, starts it, and returns once it accepts connections, then prints
#        "started". It leaves the hold: the server stays stopped, and start.sh, which starts
#        the server, releases it.
#
# Exit status 1 with the reason on standard error when stop is refused, 2 for any other word.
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

# refuse_stop WHY: says why on standard error, puts the hold back as it was and ends the script.
refuse_stop() {
  if [ "$had_hold" -eq 0 ]; then rm -f "$state/held"; fi
  echo "database.sh: $1; nothing was stopped" >&2
  exit 1
}

# stop_database: see the header; the hold is written before the first look at a container.
stop_database() {
  local server database code=0
  if [ -e "$state/held" ]; then had_hold=1; fi
  hold_service
  server=$(container_condition "$server_container") || code=$?
  [ "$code" -eq 0 ] || refuse_stop "could not say whether the server container runs (podman exited with status $code)"
  at_rest "$server" || refuse_stop "the server container is $server"
  database=$(container_condition "$postgres_container") || code=$?
  [ "$code" -eq 0 ] || refuse_stop "could not say whether the database container runs (podman exited with status $code)"
  if [ "$database" = running ]; then
    podman stop --time 60 "$postgres_container" >/dev/null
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
