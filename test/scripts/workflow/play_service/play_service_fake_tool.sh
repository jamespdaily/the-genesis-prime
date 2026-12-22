#!/bin/bash
# A stand-in for `podman`, `lsof` and `gh`, copied under each name into a test's folder
# of fakes (test/scripts/workflow/play_service/play_service_support.gleam). It records every call as one line
# in $FAKE_DIR/calls and answers from the files planted in $FAKE_DIR/answers:
#
#   KEY.exit    one exit status per line; the nth call gets the nth line, the
#               last line stands for every later call; no file means 0
#   KEY.out     what the call prints on standard output
#   KEY.err     what it prints on standard error
#   KEY.block   the call writes its process id to KEY.pid and waits, so it ends
#               only when its caller ends it
#   KEY.hold    the call prints KEY.out and KEY.err as usual, then writes its process id to
#               KEY.pid and waits, so it ends only when its caller ends it (a server that
#               said it is ready and goes on running)
#   KEY.livelock  the call also makes $GENESIS_HOME/live.lock: a live session that takes the
#               lock while the call runs
#
# The key is worked out from the call: info, exists.NAME, status.NAME (inspect of
# the status), labels.NAME (inspect of the labels), running.NAME (inspect of
# State.Running), started.NAME (inspect of State.StartedAt), identity.NAME (inspect of the
# id), logs.NAME (logs, whatever its --since), stop.NAME (stop), start.NAME (start), ready
# (exec of pg_isready), machine.start, network.exists, image.exists and image.prune,
# build, images, rmi, tag, postgres.make (run -d --name, no --replace), server (run
# --replace), migrate (run --rm with an --entrypoint other than /bin/sh), scan
# (run --rm --entrypoint /bin/sh), connections (lsof), token (gh auth ...: what `gh auth token --user
# LOGIN` prints), curl (the alert's post; the token on its standard input is read and
# dropped) and checks (every other gh call). Each gh call also adds a line to $FAKE_DIR/gh.tokens,
# `TOKEN ARGUMENTS`, where TOKEN is the GH_TOKEN the call was given (`unset` when none).
# A psql call that reads its statements from standard input (`-f -`) also appends them to
# $FAKE_DIR/psql.statements.
# A `server` call also writes its environment to $FAKE_DIR/server.env.
# Each call also adds a line to $FAKE_DIR/holds, `held` or `free`, for whether the play service's
# hold file ($GENESIS_HOME/play-service/held) stood when the call was made: line n answers line n
# of calls, so a test can tell what was written before which call. The same goes for
# $FAKE_DIR/locks, `locked` or `free`, for whether the updater's lock folder
# ($GENESIS_HOME/play-service/update.lock) stood, and $FAKE_DIR/owners for the process id its owner
# file held, or `none`.
# The soak launcher's tools (test/scripts/workflow/soak/soak_support.gleam copies this script
# under their names too): createdb, dropdb, psql and launchctl answer to their own name, erl to server (the environment it
# started with is written to server.env as for podman's server); the
# migration script answers to migrate; git answers to git.SUBCOMMAND (after any -C DIR); gleam
# answers to build, alarms (run -m soak/soak_alarm), prepare.N (the sitting bot's --prepare
# of the Nth bot named, in the order the names first appear) and bot.N (its --prepared); the
# --as value of each is also written to $FAKE_DIR/as.KEY.
# A call that no key names answers 99 without a file, so a call a test did not
# plan fails closed.

fakes=${FAKE_DIR:?FAKE_DIR names the folder of fakes}
answers=$fakes/answers
tool=${0##*/}
printf '%s %s\n' "$tool" "$*" >>"$fakes/calls"
if [ -e "${GENESIS_HOME:-/nonexistent}/play-service/held" ]; then echo held; else echo free; fi >>"$fakes/holds"
if [ -d "${GENESIS_HOME:-/nonexistent}/play-service/update.lock" ]; then echo locked; else echo free; fi >>"$fakes/locks"
owner=$(cat "${GENESIS_HOME:-/nonexistent}/play-service/update.lock/owner" 2>/dev/null) || owner=
echo "${owner:-none}" >>"$fakes/owners"

if [ "$tool" = psql ] && [[ " $* " == *" -f - "* ]]; then cat >>"$fakes/psql.statements"; fi

key=unplanned
if [ "$tool" = lsof ]; then
  key=connections
elif [ "$tool" = gh ]; then
  printf '%s %s\n' "${GH_TOKEN-unset}" "$*" >>"$fakes/gh.tokens"
  if [ "$1" = auth ]; then key=token; else key=checks; fi
elif [ "$tool" = erl ]; then
  key=server
elif [ "$tool" = curl ]; then
  cat >/dev/null
  key=curl
elif [ "$tool" = createdb ] || [ "$tool" = dropdb ] || [ "$tool" = launchctl ] || [ "$tool" = migrate ] || [ "$tool" = psql ]; then
  key=$tool
elif [ "$tool" = git ]; then
  if [ "$1" = -C ]; then key=git.$3; else key=git.$1; fi
elif [ "$tool" = gleam ]; then
  case "$*" in
    build*) key=build ;;
    *soak/soak_alarm*) key=alarms ;;
    *bots/sitting_bot*)
      call="$*"
      name=${call##*--as }
      name=${name%% --*}
      # The bot's number is the order its name was first seen in: the launcher prepares bot 1, 2, ...
      # one after another before any bot runs, so a test plants bot N without knowing the name.
      number=$(grep -n -x -F -- "$name" "$fakes/names" 2>/dev/null | head -n 1 | cut -d: -f1)
      if [ -z "$number" ]; then
        printf '%s\n' "$name" >>"$fakes/names"
        number=$(wc -l <"$fakes/names" | tr -d ' ')
      fi
      if [[ "$*" == *--prepared* ]]; then key=bot.$number; else key=prepare.$number; fi
      printf '%s\n' "$name" >>"$fakes/as.$key"
      ;;
  esac
else
  case "$1" in
    info) key=info ;;
    logs) key=logs.${*: -1} ;;
    stop) key=stop.${*: -1} ;;
    start) key=start.${*: -1} ;;
    exec) key=ready ;;
    machine) key=machine.$2 ;;
    network) key=network.$2 ;;
    image) key=image.$2 ;;
    build) key=build ;;
    images) key=images ;;
    rmi) key=rmi ;;
    tag) key=tag ;;
    run)
      case "$*" in
        *'--entrypoint /bin/sh'*) key=scan ;;
        *--entrypoint*) key=migrate ;;
        *--replace*) key=server ;;
        *) key=postgres.make ;;
      esac
      ;;
    container)
      case "$2" in
        exists) key=exists.$3 ;;
        inspect)
          case "$*" in
            *State.StartedAt*) key=started.${*: -1} ;;
            *State.Status*) key=status.${*: -1} ;;
            *genesis.revision*) key=labels.${*: -1} ;;
            *State.Running*) key=running.${*: -1} ;;
            *'{{.Id}}'*) key=identity.${*: -1} ;;
          esac
          ;;
      esac
      ;;
  esac
fi

# What the server container's start would find in its environment: the exported GENESIS_
# variables of the call, and (for the soak launcher's server) the Postgres address and the
# crash dump file, one per line, in $fakes/server.env. No password is written.
if [ "$key" = server ]; then env | grep -E '^(GENESIS_|PGHOST=|PGPORT=|PGUSER=|PGDATABASE=|ERL_CRASH_DUMP=)' >"$fakes/server.env" || true; fi

if [ ! -e "$answers/$key.exit" ] && [ ! -e "$answers/$key.out" ] && [ ! -e "$answers/$key.err" ] && [ ! -e "$answers/$key.block" ]; then
  echo "fake $tool: no answer planted for $key" >&2
  exit 99
fi

if [ -e "$answers/$key.livelock" ]; then mkdir -p "$GENESIS_HOME/live.lock"; fi

if [ -e "$answers/$key.block" ]; then
  echo $$ >>"$answers/$key.pid"
  exec sleep 600
fi

count=$(($(cat "$answers/$key.count" 2>/dev/null || echo 0) + 1))
echo "$count" >"$answers/$key.count"
if [ -e "$answers/$key.out" ]; then cat "$answers/$key.out"; fi
if [ -e "$answers/$key.err" ]; then cat "$answers/$key.err" >&2; fi
if [ -e "$answers/$key.hold" ]; then
  echo $$ >>"$answers/$key.pid"
  exec sleep 600
fi
status=$(sed -n "${count}p" "$answers/$key.exit" 2>/dev/null || true)
[ -n "$status" ] || status=$(tail -n 1 "$answers/$key.exit" 2>/dev/null || true)
exit "${status:-0}"
