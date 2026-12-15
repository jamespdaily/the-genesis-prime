#!/usr/bin/env bash
# The soak launcher: plays sitting bots against a scratch copy of the server for hours and keeps
# what an alarm needs. launchd starts it at load and every 5 minutes (install.sh); it ends
# when a run ends, so the next start is the next run.
#
# One run, in order:
#   1. reads ~/.genesis-prime/env.sh; refuses (the log says which name) when
#      GENESIS_SOAK_SOURCE_DATABASE or GENESIS_SOAK_NEAR is not set, when the source is the play
#      database genesis_play, when GENESIS_SOAK_PGPORT is 5434 (the play Postgres container), or
#      when erl, gleam, git, createdb, dropdb, psql or lsof is not on the PATH (launchd's PATH is
#      the one install.sh wrote)
#   2. ends with status 0, doing nothing, while a live session holds ~/.genesis-prime/live.lock
#      or for an hour after a server that ended on its own (the file `cooldown`)
#   3. takes the lock $soak/run.lock (a folder, its owner file the process id): a running
#      owner's lock ends this start with status 0, a stale one is taken over as update.sh's is
#   4. deletes recording folders older than 3 days and run folders older than 14 days
#   5. refuses to start when a soak port is held (lsof): the soak never binds a port of the play
#      server, which are 6600, 23115 and 24000
#   6. makes the run folder $soak/runs/<id>, brings the soak's own checkout of origin/main
#      ($soak/repository) up to date and builds it; a build that fails is the events line
#      "build failed" and status 1
#   7. drops the old scratch copy gp_soak_run and makes a new one with `createdb -T` from the
#      source database, on the host Postgres (GENESIS_SOAK_PGHOST, default 127.0.0.1, and
#      GENESIS_SOAK_PGPORT, default 5433, as GENESIS_SOAK_PGUSER, default postgres, with the
#      password of $home/dev-postgres-ipv4-password), then migrates the copy; the source is never
#      migrated, and a failed migration ends the run before any server. The server and the bots
#      use the same host and port, whatever env.sh exports as PGHOST, PGPORT and PGUSER
#   8. prepares each sitting bot (`--prepare`) so the server can record its account, starts the
#      server (soak/soak_server) with its output in server.log and waits for its ready line
#      (GENESIS_SOAK_READY_SECONDS, default 900: the trial took 291 s); no line in time is the
#      events line "server not ready" and status 1, with the server stopped and no bot started
#   9. starts the bots (`--prepared`) and watches: a bot that ends is started again, at once when
#      it ran its minutes, and after a minute, with the events line "bot N ended early", when
#      it did not; an rss line each minute; the alarm rule (soak/soak_alarm) each minute; a
#      quiet round every 2 hours, in which no bot plays for 4 minutes so the memory rule has
#      samples to judge; the server and bots stopped after 8 hours, so the next start is a new run
#
# The run ends when:
#   - the live lock appears: the events line "stop asked: live lock", SIGTERM to the bots then the
#     server (SIGKILL after GENESIS_SOAK_KILL_GRACE_SECONDS, default 60, as stop.sh does), the run
#     folder kept, status 0
#   - the server ends on its own: the events line "server ended (status N)", the bots stopped,
#     the log, the events and erl_crash.dump kept, no run for an hour, status 1
#   - the launcher is told to stop (SIGTERM or SIGINT): stopped as for the live lock
#
# Files: $soak/runs/<id>/{server.log, events.log, rss.log, alarms.log, erl_crash.dump,
# recordings/, bot-N.log, alerted/}. The alarm rule's lines go to alarms.log once each, and one
# line per alarm kind per run to Discord through the play service's `alert` (lib.sh), which
# logs "no alert sent" when env.sh sets no channel. A failure of the launcher itself (a held
# port, a failed checkout, build, copy or migration, no ready line) is alerted once for each
# step that fails (the file $soak/failure holds the step), until a later run gets past that step.
#
# Values a test sets, each a guess marked so: GENESIS_SOAK_RUN_ID, GENESIS_SOAK_BOT_COUNT (2),
# GENESIS_SOAK_BOT_MINUTES (30), GENESIS_SOAK_POLL_SECONDS (5, may be fractional),
# GENESIS_SOAK_ALARM_EVERY_SECONDS (60), GENESIS_SOAK_EARLY_RESTART_SECONDS (60),
# GENESIS_SOAK_QUIET_EVERY_SECONDS (7200), GENESIS_SOAK_QUIET_SECONDS (240),
# GENESIS_SOAK_SERVER_HOURS (8), GENESIS_SOAK_COOLDOWN_SECONDS (3600),
# GENESIS_SOAK_RSS_EVERY_SECONDS (60).
#
# A hung VM that stays alive and silent raises no alarm (see soak/soak_alarm).
#
# Needs the play service installed first: this sources its installed lib.sh.
# Usage: run.sh
set -u

home=${GENESIS_HOME:-$HOME/.genesis-prime}
soak=$home/soak
lib=$home/play-service/bin/lib.sh
if [ ! -f "$lib" ]; then
  echo "soak: $lib is missing; scripts/workflow/play_service/install.sh installs it" >&2
  exit 1
fi
# shellcheck source=/dev/null
. "$lib"

state=$soak
log_file=$home/soak.log
update_lock=$soak/run.lock
soak_ports=16600,33115,34000
scratch_database=gp_soak_run

log() {
  local line
  mkdir -p "$(dirname "$log_file")" "$state"
  line=$(printf '%s soak: %s' "$(date '+%Y-%m-%d %H:%M:%S')" "$*")
  printf '%s\n' "$line" >>"$log_file"
  printf '%s' "$*" >"$state/last_line"
  if [ -t 1 ]; then printf '%s\n' "$line"; fi
}

# fail KIND MESSAGE: ends the run with status 1 and alerts the failure once. The message holds
# the run's name and so is new at each start; the kind (the step that failed) is what is
# kept, in $soak/failure, until `passed KIND` finds the step done. An alert Discord did not
# take is tried again at the next start.
fail() {
  if [ "$(cat "$soak/failure" 2>/dev/null || true)" != "$1" ] && alert "soak: $2"; then
    mkdir -p "$soak" && printf '%s' "$1" >"$soak/failure"
  fi
  refuse "$2"
}

# passed KIND: the step KIND is done, so a failure of it later is alerted again.
passed() {
  if [ "$(cat "$soak/failure" 2>/dev/null || true)" = "$1" ]; then rm -f "$soak/failure"; fi
}

now() { date +%s; }

read_environment_file
source_database=${GENESIS_SOAK_SOURCE_DATABASE:-}
near=${GENESIS_SOAK_NEAR:-}
pghost=${GENESIS_SOAK_PGHOST:-127.0.0.1}
pgport=${GENESIS_SOAK_PGPORT:-5433}
pguser=${GENESIS_SOAK_PGUSER:-postgres}
bots=${GENESIS_SOAK_BOT_COUNT:-2}
minutes=${GENESIS_SOAK_BOT_MINUTES:-30}
poll=${GENESIS_SOAK_POLL_SECONDS:-5}
alarm_every=${GENESIS_SOAK_ALARM_EVERY_SECONDS:-60}
early_restart=${GENESIS_SOAK_EARLY_RESTART_SECONDS:-60}
ready_seconds=${GENESIS_SOAK_READY_SECONDS:-900}
grace=${GENESIS_SOAK_KILL_GRACE_SECONDS:-60}
quiet_every=${GENESIS_SOAK_QUIET_EVERY_SECONDS:-7200}
quiet_seconds=${GENESIS_SOAK_QUIET_SECONDS:-240}
server_hours=${GENESIS_SOAK_SERVER_HOURS:-8}
cooldown_seconds=${GENESIS_SOAK_COOLDOWN_SECONDS:-3600}
rss_every=${GENESIS_SOAK_RSS_EVERY_SECONDS:-60}
early_slack=30

[ -n "$source_database" ] || refuse "GENESIS_SOAK_SOURCE_DATABASE is not set in $home/env.sh: name the host database the soak copies"
[ -n "$near" ] || refuse "GENESIS_SOAK_NEAR is not set in $home/env.sh: name the character the bots stand near"
[ "$source_database" != genesis_play ] || refuse "GENESIS_SOAK_SOURCE_DATABASE names genesis_play, the play server's database: the soak copies a host scratch database, never that one"
[ "$pgport" != 5434 ] || refuse "GENESIS_SOAK_PGPORT is 5434, the play Postgres container's port: the soak uses the host Postgres, never that one"
for tool in erl gleam git createdb dropdb psql lsof; do
  command -v "$tool" >/dev/null 2>&1 || refuse "$tool is not on the PATH ($PATH): scripts/workflow/soak/install.sh puts the folders of the tools it finds on the agent's PATH"
done
read_config || refuse "$config_problem"
checkout=$soak/repository

if live_lock_held; then
  log_once "a live session holds $home/live.lock; nothing done"
  exit 0
fi
if [ -f "$soak/cooldown" ] && [ "$(now)" -lt "$(cat "$soak/cooldown" 2>/dev/null || echo 0)" ]; then
  log_once "cooling down after a server that ended on its own; nothing done"
  exit 0
fi

mkdir -p "$soak"

write_owner() {
  echo $$ >"$update_lock/owner.next"
  mv -f "$update_lock/owner.next" "$update_lock/owner"
}

# take_lock: makes the lock or, when it is stale, takes it over under a second folder only one
# run can make, so two runs never both remove a lock and make one (update.sh's take_lock).
took_over_from=
take_lock() {
  if mkdir "$update_lock" 2>/dev/null; then
    write_owner
    return 0
  fi
  if older_than_a_minute "$update_lock.takeover"; then
    rmdir "$update_lock.takeover" 2>/dev/null || true
  fi
  mkdir "$update_lock.takeover" 2>/dev/null || return 1
  if update_lock_is_stale; then
    took_over_from=$(update_lock_owner)
    rm -rf "$update_lock"
    if mkdir "$update_lock" 2>/dev/null; then
      write_owner
      rmdir "$update_lock.takeover"
      return 0
    fi
  fi
  rmdir "$update_lock.takeover"
  return 1
}

if ! take_lock; then
  log_once "another soak runs (process $(update_lock_owner)); nothing done"
  exit 0
fi

server_pid=
stopping=
bot_numbers=
n=1
while [ "$n" -le "$bots" ]; do
  bot_numbers="$bot_numbers $n"
  n=$((n + 1))
done

# bot_name N: the character name of bot N, which the character table's name rule takes (letters
# and one space, 5 to 30 characters): "Soak" and the number in letters, 1 as A to 26 as Z, 27 as
# AA, so no two numbers share a name. The --prepare and the --prepared call of a bot use it both.
bot_name() {
  local number=$1 letters= alphabet=ABCDEFGHIJKLMNOPQRSTUVWXYZ
  while [ "$number" -gt 0 ]; do
    number=$((number - 1))
    letters=${alphabet:$((number % 26)):1}$letters
    number=$((number / 26))
  done
  printf 'Soak %s' "$letters"
}

# signal_group SIGNAL PID: the signal to the process and the processes it started (each
# job has a group of its own).
signal_group() {
  kill -s "$1" -- "-$2" 2>/dev/null || kill -s "$1" "$2" 2>/dev/null || true
}

# kill_leftovers: ends every process this run started, writing nothing.
kill_leftovers() {
  local number pid
  for number in $bot_numbers; do
    pid=${bot_pid[$number]:-}
    [ -z "$pid" ] || signal_group KILL "$pid"
  done
  [ -z "$server_pid" ] || signal_group KILL "$server_pid"
}

cleanup() {
  kill_leftovers
  rm -rf "$update_lock"
}
trap cleanup EXIT

if [ -n "$took_over_from" ]; then
  log "took over the lock of the ended run $took_over_from"
fi

run_id=${GENESIS_SOAK_RUN_ID:-$(date +%Y-%m-%d-%H%M%S)}
run=$soak/runs/$run_id

# event TEXT: a line of events.log, which the alarm rule reads.
event() { printf 't=%s %s\n' "$(now)" "$*" >>"$run/events.log"; }

# stop_process PID: SIGTERM to the process's group, SIGKILL when it has not gone after the
# grace, and its status taken.
stop_process() {
  local pid=$1 deadline
  deadline=$(($(now) + grace))
  signal_group TERM "$pid"
  while kill -0 "$pid" 2>/dev/null && [ "$(now)" -lt "$deadline" ]; do
    sleep "$poll"
  done
  if kill -0 "$pid" 2>/dev/null; then signal_group KILL "$pid"; fi
  wait "$pid" 2>/dev/null || true
}

bot_pid=()
bot_started=()
bot_restart_at=()

# stop_bot N: ends bot N if it runs, with the plain event "bot N ended".
stop_bot() {
  local pid=${bot_pid[$1]:-}
  if [ -n "$pid" ]; then
    stop_process "$pid"
    bot_pid[$1]=
    event "bot $1 ended"
  fi
  bot_restart_at[$1]=0
}

stop_bots() {
  local number
  for number in $bot_numbers; do stop_bot "$number"; done
}

# stop_all REASON: what a stop the launcher asked for is: the event, the bots, then the server.
stop_all() {
  [ -z "$stopping" ] || return 0
  stopping=1
  event "stop asked: $1"
  stop_bots
  if [ -n "$server_pid" ]; then stop_process "$server_pid"; fi
}

on_signal() {
  trap - TERM INT
  if [ -d "$run" ]; then stop_all "launcher signalled"; fi
  exit 0
}
trap on_signal TERM INT

# cleanup_old: recordings older than 3 days and run folders older than 14 days.
find "$soak/runs" -mindepth 3 -maxdepth 3 -path '*/recordings/*' -mmin +4320 -exec rm -rf {} + 2>/dev/null
find "$soak/runs" -mindepth 1 -maxdepth 1 -type d -mmin +20160 -exec rm -rf {} + 2>/dev/null

if held=$(lsof -nP -iTCP:"$soak_ports" -sTCP:LISTEN 2>/dev/null) && [ -n "$held" ]; then
  fail port "a port is held ($soak_ports are the soak's): $(printf '%s' "$held" | head -n 1 | tr -s ' ')"
fi
passed port

mkdir -p "$run/recordings" "$run/alerted"
log "run $run_id starts: $bots bots of $minutes minutes, ports $soak_ports"

if [ ! -d "$checkout" ]; then
  git clone --quiet "$remote" "$checkout" >>"$run/build.log" 2>&1 || { event "build failed: no clone"; fail checkout "the checkout of $remote could not be made"; }
fi
if ! { git -C "$checkout" fetch --quiet origin "$branch" && git -C "$checkout" reset --quiet --hard "origin/$branch"; } >>"$run/build.log" 2>&1; then
  event "build failed: the checkout could not be brought up to date"
  fail checkout "the checkout $checkout could not be brought up to date; see $run/build.log"
fi
passed checkout
if ! (cd "$checkout" && gleam build) >>"$run/build.log" 2>&1; then
  event "build failed"
  fail build "the build failed; see $run/build.log"
fi
passed build

PGHOST=$pghost
PGPORT=$pgport
PGUSER=$pguser
PGPASSWORD=$(cat "$home/dev-postgres-ipv4-password" 2>/dev/null || true)
export PGHOST PGPORT PGUSER PGPASSWORD
dropdb --if-exists -h "$pghost" -p "$pgport" -U "$pguser" "$scratch_database" >>"$run/copy.log" 2>&1 ||
  fail copy "the old copy $scratch_database could not be dropped; see $run/copy.log"
createdb -h "$pghost" -p "$pgport" -U "$pguser" -T "$source_database" "$scratch_database" >>"$run/copy.log" 2>&1 ||
  fail copy "the copy of $source_database could not be made (is it in use?); see $run/copy.log"
# A copy made with a template keeps no database setting; the source's (its search_path, once the
# tables are in named schemas) go onto the copy before it is migrated.
settings=$("$checkout/scripts/data/database_settings.sh" "$source_database" 2>>"$run/copy.log") ||
  fail copy "the settings of $source_database could not be read; see $run/copy.log"
while IFS= read -r setting; do
  [ -n "$setting" ] || continue
  psql -X -q -v ON_ERROR_STOP=1 -d postgres -c "alter database \"$scratch_database\" set $setting" >>"$run/copy.log" 2>&1 ||
    fail copy "the setting $setting of $source_database could not be copied; see $run/copy.log"
done <<<"$settings"
passed copy
"$checkout/scripts/data/apply_migrations.sh" "$scratch_database" >>"$run/copy.log" 2>&1 ||
  fail migrate "the migrations failed on $scratch_database; see $run/copy.log"
passed migrate

# shellcheck source=/dev/null
. "$checkout/scripts/setup/environment.sh"
# env.sh was read again by the line above and sets PGHOST, PGPORT and PGUSER for the host's own
# use: the server and the bots take the soak's, the Postgres the copy was made on.
PGHOST=$pghost
PGPORT=$pgport
PGUSER=$pguser
PGPASSWORD=$(cat "$home/dev-postgres-ipv4-password" 2>/dev/null || true)
PGDATABASE=$scratch_database
GENESIS_GAME_ADDRESS=127.0.0.1
GENESIS_REALM_NAME=soak
GENESIS_RECORD_DIR=$run/recordings
ERL_CRASH_DUMP=$run/erl_crash.dump
export PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE GENESIS_GAME_ADDRESS GENESIS_REALM_NAME GENESIS_RECORD_DIR ERL_CRASH_DUMP
unset GENESIS_PLAY_ACCOUNT GENESIS_PLAY_PGPASSWORD GENESIS_PLAY_PASSWORD GENESIS_PLAY_ADDRESS

accounts=
for number in $bot_numbers; do
  prepared=$(cd "$checkout" && gleam run -m bots/sitting_bot -- --near "$near" --as "$(bot_name "$number")" --walk circle --minutes "$minutes" --prepare --ports "$soak_ports" 2>>"$run/bot-$number.log") ||
    { event "prepare failed for bot $number"; fail prepare "bot $number could not be prepared; see $run/bot-$number.log"; }
  login=$(printf '%s\n' "$prepared" | sed -n 's/^prepared: list \([^ ]*\) in GENESIS_RECORD_ACCOUNTS.*/\1/p' | head -n 1)
  [ -n "$login" ] || { event "prepare failed for bot $number"; fail prepare "bot $number was prepared but named no account"; }
  accounts=${accounts:+$accounts,}$login
done
GENESIS_RECORD_ACCOUNTS=$accounts
export GENESIS_RECORD_ACCOUNTS
passed prepare

set -m
(cd "$checkout" && exec erl +S 6 +hmqd off_heap -noshell -pa build/dev/erlang/*/ebin -eval 'genesis_prime@@main:run(soak@soak_server)') >"$run/server.log" 2>&1 </dev/null &
server_pid=$!
set +m
started_at=$(now)
event "server started"

# wait_for_ready: 0 at the ready line (looked for before the server's life, so a server that
# said it and ended is ready), 2 when the server ended without it, 1 at the deadline.
wait_for_ready() {
  local deadline=$(($(now) + ready_seconds))
  while :; do
    if grep -q 'game tables and serves the STS login' "$run/server.log" 2>/dev/null; then return 0; fi
    if ! kill -0 "$server_pid" 2>/dev/null; then return 2; fi
    [ "$(now)" -lt "$deadline" ] || return 1
    sleep "$poll"
  done
}

# server_ended: the server ended on its own: the event, the bots stopped, one last alarm
# pass, and no run for an hour.
server_ended() {
  local status=0
  wait "$server_pid" 2>/dev/null || status=$?
  stopping=1
  event "server ended (status $status)"
  stop_bots
  server_pid=
  echo $(($(now) + cooldown_seconds)) >"$soak/cooldown"
  check_alarms
  log "the server ended on its own (status $status); no run for $cooldown_seconds s; the run folder $run is kept"
  exit 1
}

# check_alarms: the alarm rule over the run's logs; each new line is kept in alarms.log, and
# the first of its kind is alerted.
check_alarms() {
  local found line kind
  found=$(cd "$checkout" && gleam run -m soak/soak_alarm -- "$run" 2>>"$run/alarm-tool.log") || {
    log_once "the alarm check failed; see $run/alarm-tool.log"
    return 0
  }
  printf '%s\n' "$found" | while IFS= read -r line; do
    [ -n "$line" ] || continue
    if ! grep -qF -- "$line" "$run/alarms.log" 2>/dev/null; then
      printf 't=%s %s\n' "$(now)" "$line" >>"$run/alarms.log"
      kind=${line%%:*}
      if [ ! -e "$run/alerted/$kind" ]; then
        : >"$run/alerted/$kind"
        alert "soak run $run_id: $line (all in $run/alarms.log)" || true
      fi
    fi
  done
}

wait_for_ready
case $? in
  0) ;;
  2) server_ended ;;
  *)
    stopping=1
    event "server not ready"
    stop_process "$server_pid"
    server_pid=
    fail ready "the server said no ready line in $ready_seconds s; see $run/server.log"
    ;;
esac
passed ready

# start_bot N: the bot on the soak's ports, in a group of its own.
start_bot() {
  set -m
  (cd "$checkout" && exec gleam run -m bots/sitting_bot -- --near "$near" --as "$(bot_name "$1")" --walk circle --minutes "$minutes" --prepared --ports "$soak_ports") >>"$run/bot-$1.log" 2>&1 </dev/null &
  bot_pid[$1]=$!
  set +m
  bot_started[$1]=$(now)
  bot_restart_at[$1]=0
  event "bot $1 started"
}

# check_bot N: a bot that ended is written down and started again: at once when it ran its
# minutes, after the early restart wait when it did not (that is an alarm).
check_bot() {
  local pid=${bot_pid[$1]:-} status=0 elapsed
  if [ -n "$pid" ]; then
    kill -0 "$pid" 2>/dev/null && return 0
    wait "$pid" 2>/dev/null || status=$?
    elapsed=$(($(now) - ${bot_started[$1]}))
    bot_pid[$1]=
    printf 'the bot ended with status %s after %s s\n' "$status" "$elapsed" >>"$run/bot-$1.log"
    if [ $((elapsed + early_slack)) -lt $((minutes * 60)) ]; then
      event "bot $1 ended early"
      bot_restart_at[$1]=$(($(now) + early_restart))
      return 0
    fi
    event "bot $1 ended"
    start_bot "$1"
    return 0
  fi
  if [ "${bot_restart_at[$1]:-0}" -gt 0 ] && [ "$(now)" -ge "${bot_restart_at[$1]}" ]; then
    start_bot "$1"
  fi
}

for number in $bot_numbers; do start_bot "$number"; done

next_alarm=$(now)
next_rss=$(now)
next_quiet=$(($(now) + quiet_every))
quiet_until=0
while :; do
  sleep "$poll"
  if live_lock_held; then
    stop_all "live lock"
    log "a live session holds $home/live.lock; run $run_id stopped, its folder kept"
    exit 0
  fi
  kill -0 "$server_pid" 2>/dev/null || server_ended
  t=$(now)
  if [ $((t - started_at)) -ge $((server_hours * 3600)) ]; then
    stop_all "server hours"
    log "run $run_id ran its $server_hours hours; the next start is a new run"
    exit 0
  fi
  if [ "$t" -ge "$next_rss" ]; then
    rss=$(ps -o rss= -p "$server_pid" 2>/dev/null | tr -d ' ')
    if [ -n "$rss" ]; then printf 'rss t=%s mib=%s\n' "$t" $((rss / 1024)) >>"$run/rss.log"; fi
    next_rss=$((t + rss_every))
  fi
  if [ "$quiet_until" -eq 0 ] && [ "$t" -ge "$next_quiet" ]; then
    event "quiet round begins"
    stop_bots
    quiet_until=$((t + quiet_seconds))
  elif [ "$quiet_until" -gt 0 ] && [ "$t" -ge "$quiet_until" ]; then
    event "quiet round ends"
    for number in $bot_numbers; do start_bot "$number"; done
    quiet_until=0
    next_quiet=$((t + quiet_every))
  fi
  if [ "$quiet_until" -eq 0 ]; then
    for number in $bot_numbers; do check_bot "$number"; done
  fi
  if [ "$t" -ge "$next_alarm" ]; then
    check_alarms
    next_alarm=$((t + alarm_every))
  fi
done
