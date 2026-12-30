#!/usr/bin/env bash
# Keeps the play server on main. launchd runs it every 2 minutes (install.sh);
# each run does what the state asks and logs to ~/.genesis-prime/play-service.log
# one line for each action, and one line for a decision that is new (the same
# decision at the next run is not written again):
#
#   live lock held, or the service held (a hold)           does nothing at all, and once the lock or
#                                                            hold has stood over an hour while main's
#                                                            commit is not the one the server runs,
#                                                            posts one alert line (alert_stale_stands
#                                                            in lib.sh), once per lock or hold
#   Podman machine down                                    starts it
#   Postgres container missing or stopped                  makes or starts it, and waits for it
#   main's commit new, its check run passed, and no image  builds genesis-play:<commit> from a
#     of it yet                                              clean `git archive` of it, and refuses
#                                                            an image that holds a file of the client's
#   main's commit new, its check run passed, and its image   records it as deployed ($state/recorded) and
#     inputs (what release/Containerfile copies, and           logs one line; no build, no migration, no
#     priv/migrations, compared by git blob hashes) those      restart, so a merge of tools, tests or
#     of the commit the server runs                            guidance never touches the running server
#   main's commit new and its check run passed, the server   waits (one log line): no migration, no restart,
#     runs and a game connection is open (the newest           asked again at the next run; the wait is
#     sitting folder of the running commit holds a game        at most 3 hours from the first run that
#     connection recording written in the last 5 minutes       waited, and its clock starts again at any
#     whose last line is not a closed line)                    run that finds no connection open
#   main's commit new and its check run passed, the server   applies the new migrations to the play
#     stopped, or no game connection open, or the 3 hours      database, then replaces the server container
#     passed
#                                                            and waits for its ready line; after 3 hours
#                                                            with a connection open it logs one line and
#                                                            posts one alert line (alert in lib.sh)
#   main's commit new and its image does not build, or     posts one alert line naming the commit, once
#     its migrations or places do not apply                  per commit and failure (alert_once), then does
#                                                            what the row below on a stopped server or a
#                                                            changed address says, and exits 1
#   the new container does not come up                     logs its state and exit code, has the image of
#                                                            the last revision that came up apply its own
#                                                            places, puts that revision back, and does not
#                                                            try the failed commit again
#   a deploy came up                                       removes dangling images and every
#                                                            genesis-play image but the running one and
#                                                            the last good one
#   main's commit new and its tree the one that passed     deploys it as above, without waiting for its own
#     runs of check and tools tested (tested_tree.sh)         run (a pull request merged by a merge commit)
#   main's commit new, server check red, missing or not    nothing for that commit; it is asked again
#     finished                                               at the next run (a docs job's result is not looked at)
#   main's commit holds no release/Containerfile           nothing, and it is not asked about again
#                                                            (the commits before the service existed)
#   this Mac's address changed, or the server stopped      replaces the server container with the same
#                                                            image, no build (also at the end of a run
#                                                            that recorded a commit, or whose build or
#                                                            migrations failed); the image applies its own
#                                                            places first
#   none of these                                          nothing
#
# The server container is not started before Postgres answers, and restarts at
# most 5 times by itself. The address is GENESIS_PLAY_ADDRESS of
# ~/.genesis-prime/env.sh, worked out at each run, and the server container is
# labelled with the commit and the address it was given, which is how the next
# run knows what is deployed (a running container's labels cannot change, so a commit
# recorded without a restart is a line "COMMIT DEPLOYED" in $state/recorded, valid while the
# container still runs DEPLOYED; $state/waiting_since holds "DEPLOYED SINCE", the commit the
# server runs and the epoch second of the first run that waited for a connection of it, kept
# while newer commits arrive and removed by any run that finds no connection open);
# $state/good names the last commit that came up and
# $state/skipped the commits not to try again. Once a commit's check run passed, the
# installed copies of these scripts (in $state/bin) are replaced with the commit's, and
# when one differs the run starts again as the commit's own update.sh (once; the process and
# its lock stay), so the commit's paths, its launcher and its migration entrypoint are the
# ones that act. The commit's scripts are the folder of its tree that holds update.sh and
# lib.sh side by side, wherever it is; a commit with none or several such folders, or with a
# script that fails `bash -n`, installs nothing and is not deployed (logged once, asked again).
# The run that starts again deploys the commit whose scripts it is (GENESIS_PLAY_REEXEC), not
# the remote's branch as read again; a commit merged since is asked at the next run.
# $state/scripts_commit names the commit the installed scripts came from; an image of any other
# commit (the restart of the running one, the put-back of the last good one) is started and
# waited for with the lib.sh of its own commit.
#
# Only one run goes at a time: the lock is the folder $state/update.lock, whose
# owner file (the process id) is written whole by a move. A lock whose owner is
# gone is taken over, and one with no owner file stays held for a minute (its
# taker is still writing it). control.sh and database.sh stop take the same lock. The hold
# ($state/held) is looked at once the lock is held, not before: a hold made while the run took
# its lock (stop.sh --hold writes it without the lock) ends the run, which releases the lock.
# Needs git, gh (it reads the commit's check runs; the build holds no login), podman, and
# ~/.genesis-prime/play-service/
# config.sh from install.sh: the remote, the repository and, to follow a branch
# other than main before it merges, a `branch=` line. Exits 0 when it did nothing
# or deployed, 1 when a step failed (the log says which; a server that did not
# come up is replaced by the last good one). A deploy whose server does not come up
# posts one line to the Discord channel (alert in lib.sh): the commit, how it failed and
# whether the last good revision is back up. The restart of an unchanged commit posts none.
#
# GitHub is asked only as jamespdaily, never as gh's active login (a work account on Jim's Mac,
# and this job starts by itself with nothing in its environment but PATH): with the GH_TOKEN of
# the environment when it has one, else with that login's token from `gh auth token --user
# jamespdaily` (a local read). The token is exported, so git's credential helper (gh) gives the
# same token to a fetch or a clone. With neither, the log says so, GitHub is not asked, nothing
# is built, the server is still restarted when it needs it, and the run ends with status 1.
#
# A lock or hold that has stood over an hour posts one line naming its holder, whether the
# holder's process runs and the command that releases it; the updater never takes a lock
# or a hold over. The age is the mtime of the lock's owner record (of the lock folder when
# it has none) or of $state/held; the once-marker is $state/stale_lock_alerted or
# stale_hold_alerted, removed when the lock or hold is gone.
#
# GENESIS_PLAY_UP_SECONDS (default 900, by the clock) and GENESIS_PLAY_POLL_SECONDS
# (default 1, the sleep between asks) set how long a new container has to say its ready
# line; the log says "came up after N s", how long it took; GENESIS_PLAY_WAIT_SECONDS
# (default 10800) sets how long a deploy waits for game connections to close.
#
# Usage: update.sh
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

if lock_kept; then
  trap 'rm -rf "$update_lock"' EXIT
fi
forget_closed_wait
alert_stale_stands
if live_lock_held; then
  log_once "a live session holds $home/live.lock; nothing done"
  exit 0
fi

mkdir -p "$state"

if ! take_lock; then
  log_once "another update runs (process $(update_lock_owner)); nothing done"
  exit 0
fi
context=
scripts_folder=
launcher_folder=
cleanup() {
  rm -rf "$update_lock"
  [ -z "$context" ] || rm -rf "$context"
  [ -z "$scripts_folder" ] || rm -rf "$scripts_folder"
  [ -z "$launcher_folder" ] || rm -rf "$launcher_folder"
}
trap cleanup EXIT

# The hold is looked at once the lock is held: a stop.sh --hold or database.sh stop run while
# this run took the lock (stop.sh writes the hold without the lock) is seen here, and the
# run ends and releases the lock at once, before it asks GitHub or Podman anything.
if [ -e "$state/held" ]; then
  log_once "the service is held (stop.sh --hold or database.sh stop; start.sh releases it); nothing done"
  exit 0
fi

load_environment
load_config

machine_up || { log "the Podman machine could not be started"; exit 1; }
ensure_postgres || exit 1

# ci_passed COMMIT: 0 when the commit's server check run (the `check` job of
# .github/workflows/check.yml) finished well, 1 when it has none or it is red or not
# finished, 2 when GitHub could not be asked. The docs workflow's jobs do not count:
# a newer commit cancels a publish that is still waiting.
ci_passed() {
  local runs
  runs=$(gh api "repos/$repository/commits/$1/check-runs" \
    --jq '.check_runs[] | select(.name == "check") | "\(.status):\(.conclusion)"') || return 2
  [ -n "$runs" ] || return 1
  if printf '%s\n' "$runs" | grep -qv '^completed:\(success\|skipped\|neutral\)$'; then
    return 1
  fi
}

# fetch_repository: brings the bare copy of the remote in $state up to date, making it
# when there is none.
fetch_repository() {
  if [ -d "$state/repository.git" ]; then
    git -C "$state/repository.git" fetch --quiet origin "+refs/heads/$branch:refs/heads/$branch"
  else
    git clone --quiet --bare "$remote" "$state/repository.git"
  fi
}

# build_image COMMIT: builds the image of the commit from a clean archive of it
# and refuses it when it holds a file of the client's. The image gets its commit's
# name only once its check has passed, since a later run deploys an image of that
# name without a build. Gives 2 for a commit with no release/Containerfile.
build_image() {
  local commit=$1
  # The caller tests this function's status, which turns set -e off inside it:
  # each step that can fail ends it with return.
  context=$(mktemp -d "$state/context.XXXXXX") || return 1
  fetch_repository || return 1
  git -C "$state/repository.git" archive "$commit" | tar -x -C "$context" || return 1
  if [ ! -f "$context/release/Containerfile" ]; then
    skip_commit "$commit"
    log "$commit holds no release/Containerfile, so it is not deployed and not asked about again"
    return 2
  fi
  log "building genesis-play:$commit"
  podman build --quiet --build-arg "REVISION=$commit" \
    -t genesis-play:unchecked -f "$context/release/Containerfile" "$context" >/dev/null || return 1
  local client_folders=("$tables" "$terrain")
  [ ! -d "$client_files" ] || client_folders+=("$client_files")
  "$here/check_image.sh" genesis-play:unchecked "${client_folders[@]}" || return 1
  podman tag genesis-play:unchecked "genesis-play:$commit"
}

# migrate IMAGE: applies the migrations and the place files the image holds to the play
# database.
migrate() {
  podman run --rm --network "$network" \
    -e PGHOST="$postgres_container" -e PGPORT=5432 -e PGUSER=postgres -e PGPASSWORD \
    --entrypoint /migrate/scripts/data/apply_migrations.sh "$1" "$play_database"
}

# scripts_folder_of COMMIT: sets commit_scripts to the folder of the commit's tree that holds
# update.sh and lib.sh side by side (a pair at the top of the tree is not taken). Fails with
# scripts_problem set when there is none or more than one.
scripts_folder_of() {
  local folders
  folders=$(git -C "$state/repository.git" ls-tree -r --name-only "$1" | awk '
    { count = split($0, part, "/"); if (count < 2) next
      directory = substr($0, 1, length($0) - length(part[count]) - 1)
      if (part[count] == "update.sh") updater[directory] = 1
      if (part[count] == "lib.sh") library[directory] = 1 }
    END { for (directory in updater) if (directory in library) print directory }') || folders=
  if [ -z "$folders" ]; then
    scripts_problem="no folder holds update.sh and lib.sh side by side"
    return 1
  fi
  if [ "$(printf '%s\n' "$folders" | wc -l)" -ne 1 ]; then
    scripts_problem="more than one folder holds update.sh and lib.sh side by side"
    return 1
  fi
  commit_scripts=$folders
}

# install_scripts COMMIT: replaces the installed copies of the scripts with the ones of the
# commit's scripts folder (scripts_folder_of), and sets scripts_changed to 1 when a file
# differed. Every script must pass `bash -n` first; one that does not, or a commit with no
# one folder of scripts, installs nothing, sets scripts_problem and fails. A copy that is not
# in $state/bin (a run from the repository) installs nothing.
install_scripts() {
  local commit=$1 folder script name
  scripts_changed=0
  scripts_problem=
  [ "$here" = "$state/bin" ] || return 0
  scripts_folder_of "$commit" || return 1
  folder=$commit_scripts
  scripts_folder=$(mktemp -d "$state/scripts.XXXXXX") || { scripts_problem="no staging folder could be made"; return 1; }
  git -C "$state/repository.git" archive "$commit" "$folder" | tar -x -C "$scripts_folder" || { scripts_problem="$folder could not be extracted"; return 1; }
  for script in "$scripts_folder/$folder"/*.sh; do
    [ -e "$script" ] || continue
    "$BASH" -n "$script" 2>/dev/null || { scripts_problem="$(basename "$script") in $folder fails bash -n"; return 1; }
  done
  for script in "$scripts_folder/$folder"/*.sh; do
    name=$(basename "$script")
    if ! cmp -s "$script" "$here/$name"; then
      cp "$script" "$here/$name.next"
      mv -f "$here/$name.next" "$here/$name"
      scripts_changed=1
    fi
  done
  echo "$commit" >"$state/scripts_commit"
}

# with_launcher_of COMMIT COMMAND...: runs COMMAND with the lib.sh of COMMIT's own tree
# sourced over the installed one (in a subshell, so nothing it sets stays), so an image
# is started and waited for by the launcher that was made for it, not by the launcher of
# the commit whose scripts are installed ($state/scripts_commit). Runs COMMAND as it is
# when the scripts are the commit's, when this copy is not the installed one, or when the
# commit's lib.sh cannot be had or fails `bash -n`.
with_launcher_of() {
  local commit=$1 status=0
  shift
  if [ "$here" != "$state/bin" ] || [ "$commit" = "$(cat "$state/scripts_commit" 2>/dev/null || true)" ]; then
    "$@"
    return
  fi
  git -C "$state/repository.git" cat-file -e "$commit^{commit}" 2>/dev/null || fetch_repository 2>/dev/null || true
  if ! scripts_folder_of "$commit" 2>/dev/null; then
    "$@"
    return
  fi
  launcher_folder=$(mktemp -d "$state/launcher.XXXXXX") || { "$@"; return; }
  if git -C "$state/repository.git" archive "$commit" "$commit_scripts/lib.sh" 2>/dev/null | tar -x -C "$launcher_folder" 2>/dev/null &&
    "$BASH" -n "$launcher_folder/$commit_scripts/lib.sh" 2>/dev/null; then
    (
      # shellcheck source=lib.sh
      . "$launcher_folder/$commit_scripts/lib.sh"
      "$@"
    ) || status=$?
  else
    "$@" || status=$?
  fi
  rm -rf "$launcher_folder"
  launcher_folder=
  return $status
}

# replace_server IMAGE REVISION ADDRESS: run_server, then wait_up; fails when either does.
replace_server() {
  run_server "$@" || return 1
  wait_up
}

# prune_images KEEP...: removes the dangling images and every genesis-play image
# whose tag is not one of the commits named.
prune_images() {
  local reference tag keep kept
  podman image prune --force >/dev/null || true
  for reference in $(podman images --filter 'reference=genesis-play:*' --format '{{.Repository}}:{{.Tag}}'); do
    tag=${reference##*:}
    kept=no
    for keep in "$@"; do
      [ "$tag" != "$keep" ] || kept=yes
    done
    if [ "$kept" = no ]; then
      if podman rmi "$reference" >/dev/null 2>&1; then
        log "removed the image $reference"
      fi
    fi
  done
}

# deploy COMMIT: replaces the server container with the commit's image and waits
# for it to come up. A container that does not is replaced by the last good
# revision's, and the commit is not tried again; one alert line says how it failed
# and whether the last good revision is back up (a commit that came up posts none).
# Gives 0 when the commit came up.
deploy() {
  local commit=$1 previous reason outcome
  previous=$(cat "$state/good" 2>/dev/null || true)
  log "replacing $server_container: $commit at $address (was ${deployed_commit:-none})"
  run_server "genesis-play:$commit" "$commit" "$address"
  if wait_up; then
    echo "$commit" >"$state/good"
    log "$commit came up after $up_seconds s"
    prune_images "$commit" "$commit"
    return 0
  fi
  reason=$up_failure
  skip_commit "$commit"
  if [ -n "$previous" ] && [ "$previous" != "$commit" ] && podman image exists "genesis-play:$previous"; then
    log "$commit did not come up; putting back $previous, and $commit is not tried again"
    # The database holds the failed commit's places, which the server put back would refuse or
    # could not load, so its own go in first. It is started either way: after a migration it
    # refuses the database, and says so.
    migrate "genesis-play:$previous" || log "$previous did not put its places back"
    if with_launcher_of "$previous" replace_server "genesis-play:$previous" "$previous" "$address"; then
      log "$previous is back up"
      prune_images "$previous" "$previous"
      outcome="${previous:0:8} is back up"
    else
      log "$previous did not come up either"
      outcome="${previous:0:8} did not come up either"
    fi
  else
    log "$commit did not come up, and no earlier revision came up to put back; $commit is not tried again"
    outcome="no earlier revision to put back"
  fi
  alert "genesis play: ${commit:0:8} did not come up ($reason); $outcome" || true
  return 1
}

# alert_once KIND COMMIT WHAT: posts that the commit is not deployed because it WHAT, once:
# $state/KIND_alerted holds the last commit posted. It is written when the alert was posted or
# its settings are not set; a post that failed leaves it as it was, so the next run tries again.
alert_once() {
  [ "$(cat "$state/$1_alerted" 2>/dev/null || true)" != "$2" ] || return 0
  if alert "genesis play: ${2:0:8} $3, so it is not deployed; play-service.log has the run"; then
    echo "$2" >"$state/$1_alerted"
  fi
}

# restart_when_needed: replaces the server container with the same image when this Mac's
# address changed or the server is not running, unless a live session holds the lock. The
# image applies its own places first: a commit that was not deployed may have left the
# database without them, or with its own.
restart_when_needed() {
  if [ -n "$deployed_commit" ] && { [ "$deployed_address" != "$address" ] || [ "$running" != true ]; }; then
    if live_lock_held; then
      log_once "a live session holds $home/live.lock; the server is not replaced"
      return 0
    fi
    log "replacing $server_container: $deployed_commit, address $deployed_address -> $address, running $running"
    migrate "genesis-play:$deployed_commit" || log "$deployed_commit did not put its places back"
    with_launcher_of "$deployed_commit" replace_server "genesis-play:$deployed_commit" "$deployed_commit" "$address" || exit 1
  fi
}

address=$GENESIS_PLAY_ADDRESS
read -r deployed_commit deployed_address running <<<"$(server_state)"
deployed_commit=${deployed_commit:-}
deployed_address=${deployed_address:-}
running=${running:-}
if [ ! -s "$state/good" ] && [ -n "$deployed_commit" ] && [ "$running" = true ]; then
  echo "$deployed_commit" >"$state/good"
fi

# GitHub is asked only as jamespdaily (see the header above): the GH_TOKEN of the environment, else
# that login's token. gh's active login is a work account that must never reach this project,
# and git's credential helper (gh) gives GH_TOKEN to a fetch or a clone too.
github_login_missing=
if [ -z "${GH_TOKEN:-}" ]; then
  GH_TOKEN=$(gh auth token --user jamespdaily 2>/dev/null) || GH_TOKEN=
fi
if [ -n "$GH_TOKEN" ]; then
  export GH_TOKEN
else
  unset GH_TOKEN
  github_login_missing=1
  log_once "gh holds no token for jamespdaily; GitHub is not asked and nothing is built"
fi

main_commit=
if [ -n "$github_login_missing" ]; then
  :
elif [ -n "${GENESIS_PLAY_REEXEC:-}" ]; then
  main_commit=$GENESIS_PLAY_REEXEC
elif ! main_commit=$(remote_head); then
  log_once "could not read $branch from $remote; nothing built"
  main_commit=
fi
if [ -n "$main_commit" ] && is_skipped "$main_commit"; then
  main_commit=
fi
{ read -r recorded_commit recorded_over <"$state/recorded"; } 2>/dev/null || true
if [ -n "$main_commit" ] && [ "${recorded_commit:-}" = "$main_commit" ] && [ "${recorded_over:-}" = "$deployed_commit" ]; then
  main_commit=
fi

if [ -n "$main_commit" ] && [ "$main_commit" != "$deployed_commit" ]; then
  status=0
  ci_passed "$main_commit" || status=$?
  # Reason: a merge commit whose files are the tree its pull request's passed run tested (a
  # head that was current with main) holds nothing that run did not test, so it is deployed
  # without waiting for, or whatever the result of, its own run.
  if [ "$status" = 1 ] && tested=$("$here/tested_tree.sh" "$repository" "$main_commit" check tools); then
    log "$main_commit has the files of $tested, whose check passed; not waiting for its own run"
    status=0
  fi
  case $status in
    0)
      fetch_repository || { log "could not fetch $branch to compare $main_commit with $deployed_commit; nothing done for it"; exit 1; }
      install_scripts "$main_commit" || { log_once "the scripts of $main_commit are not installed ($scripts_problem); nothing done for it, it is asked again at the next run"; exit 1; }
      if [ "$scripts_changed" = 1 ] && [ -z "${GENESIS_PLAY_REEXEC:-}" ]; then
        log "installed the scripts of $main_commit; running its update.sh"
        rm -rf "$scripts_folder"
        scripts_folder=
        GENESIS_PLAY_REEXEC=$main_commit
        export GENESIS_PLAY_REEXEC
        exec "$BASH" "$here/update.sh"
      fi
      if [ -n "$deployed_commit" ] &&
        wanted=$(image_inputs "$main_commit") && held=$(image_inputs "$deployed_commit") &&
        [ "$wanted" = "$held" ]; then
        echo "$main_commit $deployed_commit" >"$state/recorded"
        rm -f "$state/waiting_since"
        log "$main_commit has the image inputs of $deployed_commit; recorded as deployed, no rebuild and no restart"
        restart_when_needed
        exit 0
      fi
      if ! podman image exists "genesis-play:$main_commit"; then
        built=0
        build_image "$main_commit" || built=$?
        case $built in
          0) ;;
          2) exit 0 ;;
          *)
            log "building $main_commit failed; it is not migrated or deployed"
            alert_once build "$main_commit" "did not build"
            restart_when_needed
            exit 1
            ;;
        esac
      fi
      if live_lock_held; then
        log_once "a live session took the lock during the build; $main_commit is not migrated or deployed"
        exit 0
      fi
      if deploy_waits "$main_commit"; then
        exit 0
      fi
      log "applying the migrations of $main_commit to $play_database"
      if ! migrate "genesis-play:$main_commit"; then
        log "the migrations of $main_commit failed; the running server is left as it was"
        alert_once migration "$main_commit" "did not apply its migrations or places"
        restart_when_needed
        exit 1
      fi
      if live_lock_held; then
        log_once "a live session took the lock during the migration; the server is not replaced"
        exit 0
      fi
      deploy "$main_commit" || exit 1
      exit 0
      ;;
    1) log_once "the check of $main_commit has not passed or has not finished; nothing done for it" ;;
    *) log_once "could not ask GitHub for the check of $main_commit; nothing done for it" ;;
  esac
fi

restart_when_needed
[ -z "$github_login_missing" ]
