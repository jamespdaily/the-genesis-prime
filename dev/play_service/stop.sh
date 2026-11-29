#!/usr/bin/env bash
# Stops the play server container, so the game ports are free: SIGTERM, which
# stops the server's supervision tree in order and closes every recording, and
# SIGKILL after 60 s, then waits up to 30 s (GENESIS_PORT_WAIT_SECONDS) for
# ports 6600, 23115 and 24000 to have no listener, since the container's port
# forward can still hold them right after podman stop returns; when one stays
# held it names the holder on standard error and fails. Postgres keeps running.
# Prints one line: "stopped" when it stopped a running server (printed before the
# port wait, so a failed wait still says the container is stopped), "not running"
# when the container was stopped or there is none. session.sh uses the word to
# know whether to start it again.
#
# Usage: stop.sh [--hold]
#
# --hold also makes update.sh leave the service alone until start.sh releases
# it, for a stop by hand; session.sh holds the live lock instead.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

case "${1:-}" in
  "") ;;
  --hold) mkdir -p "$state" && : >"$state/held" ;;
  *) echo "usage: stop.sh [--hold]" >&2; exit 2 ;;
esac

# Waits for the game ports to have no listener; names the holder and fails past the limit.
wait_for_free_ports() {
  local limit=${GENESIS_PORT_WAIT_SECONDS:-30} waited=0 port held
  while :; do
    held=
    for port in 6600 23115 24000; do
      if lsof -nP -iTCP:"$port" -sTCP:LISTEN -t >/dev/null 2>&1; then held="$held $port"; fi
    done
    [ -n "$held" ] || return 0
    if [ "$waited" -ge $((limit * 2)) ]; then
      echo "stop.sh: port(s)$held still held $limit s after the container stopped; held by:" >&2
      for port in $held; do lsof -nP -iTCP:"$port" -sTCP:LISTEN >&2 || true; done
      return 1
    fi
    sleep 0.5
    waited=$((waited + 1))
  done
}

if container_running "$server_container"; then
  podman stop --time 60 "$server_container" >/dev/null
  log "$server_container stopped"
  echo stopped
  wait_for_free_ports
else
  echo "not running"
fi
