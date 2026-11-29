#!/usr/bin/env bash
# Runs a live client test from a short file of steps, one per line, and prints each step's seconds.
#
#   scenario.sh <file> <folder> [--pc-free] [--dry-run] [--no-shots]
#
# <folder> (new or empty) gets a screenshot after each step that acts on the client
# (NN-<step>.jpg, by screenshot.sh), unless --no-shots. --pc-free (or GENESIS_PC_FREE=1) is what
# client.sh needs to click and press keys: the file only runs on a PC that is free. --dry-run
# prints what each step would run, touching nothing. The client is started and stopped by the
# caller (client.sh start and stop), and the server runs in record mode: `wait`
# reads its recording. A step that fails ends the run, naming its line.
#
# A line is `step arguments`; blank lines and lines starting with # are skipped. The text steps
# take the rest of the line as the text, and a name is the rest of the line too.
#   click <target|x y>   rclick <target|x y>   key <tab|enter|scan> [ms]   type <text>   (client.sh)
#   chat <text>          one call: Enter, the text, Return (client.sh chat)
#   wait <event> [text] [seconds]   until the recording shows it (client.sh wait; the events are
#                        recording_wait.sh's: world, select, deleted, system <text>, answer <text>)
#   shot <label>         a screenshot by that name
#   create <0|1|9> <first> <last>   a Veteran Human Warrior Soldier from the create row under 0, 1
#                        or 9 characters (create-none, create-one, create-nine), up to and including
#                        the wait for the world; its page flow is read from the part 7 sitting's
#                        screenshots, so a change of the client's screens shows here first
#   enter <n> <count>    the n-th of <count> characters, Enter Game, wait for the world
#   give <item2_id> [count]   chat `!item <id> <count>`, wait for the answer "gave"
#   use                  the X key (scan 0x2D, the item slot); the bag is I (0x17)
#   go <args>            chat `!go <args>`, wait for the answer "moved to world"; a refusal is
#                        `chat !go ...` and `wait answer <the refusal text>` written out
#   summon <args>        chat `!summon <args>`; the answer is for the file to wait on
#   camp                 chat `/camp`, wait for character select (the client's ExitWindow slash
#                        command; the countdown is 10 s)
#   delete <n> <count> <name>   the n-th of <count> characters: click it, Delete, type the name, confirm,
#                        wait for the server's DeleteOk answer
#   expect-item <item2_id> <stack> <name>   the play database holds that stack of the item for the
#                        character
#   expect-world <world_id> <name>          the character's saved world
#   expect-deleted <name>                   no character of that name
# The three expect steps read genesis_play (127.0.0.1:GENESIS_PLAY_PGPORT, default 5434, the
# password GENESIS_PLAY_PGPASSWORD from env.sh) with psql.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
home=${GENESIS_HOME:-$HOME/.genesis-prime}
if [ -f "$home/env.sh" ]; then . "$home/env.sh"; fi

usage() { sed -n '2,10p' "$0" >&2; exit 2; }

file=
folder=
dry=
shots=1
for argument in "$@"; do
  case "$argument" in
    --pc-free) export GENESIS_PC_FREE=1 ;;
    --dry-run) dry=1 ;;
    --no-shots) shots= ;;
    -*) usage ;;
    *) if [ -z "$file" ]; then file=$argument; elif [ -z "$folder" ]; then folder=$argument; else usage; fi ;;
  esac
done
[ -n "$file" ] && [ -n "$folder" ] || usage
[ -f "$file" ] || { echo "scenario: $file is not a file" >&2; exit 2; }
if [ -z "$dry" ]; then
  mkdir -p "$folder"
  [ -z "$(ls -A "$folder")" ] || { echo "scenario: $folder is not empty" >&2; exit 2; }
fi

# Runs client.sh with the arguments, or prints them on a dry run; a failure ends the whole run (a
# step is called where set -e does not apply, so a macro would otherwise go on).
client() {
  if [ -n "$dry" ]; then
    echo "    client.sh $*"
  elif ! "$here/client.sh" "$@"; then
    echo "scenario: client.sh $* failed; the run ends here" >&2
    exit 1
  fi
}

# Lets the client draw a screen it changes without telling the server (the creation pages, a
# selected character, a dialog), where no recording event can be waited on.
page_settle() {
  if [ -n "$dry" ]; then echo "    (settle 2 s)"; else sleep 2; fi
}

# Runs one psql query against the play database with the variables given as -v arguments (read from standard input,
# which psql interpolates, unlike -c); prints the one value.
play_query() {
  local query=$1
  shift
  if [ -n "$dry" ]; then echo "    psql: $query ($*)"; return 0; fi
  : "${GENESIS_PLAY_PGPASSWORD:?set GENESIS_PLAY_PGPASSWORD in ~/.genesis-prime/env.sh}"
  PGHOST=127.0.0.1 PGPORT=${GENESIS_PLAY_PGPORT:-5434} PGUSER=postgres PGPASSWORD=$GENESIS_PLAY_PGPASSWORD PGDATABASE=genesis_play \
    psql -X -q -A -t -v ON_ERROR_STOP=1 "$@" -f - <<< "$query"
}

# Fails the run unless $1 (what the database held) equals $2 (what the step expects), naming $3.
expect_equal() {
  [ -z "$dry" ] || return 0
  [ "$1" = "$2" ] || { echo "scenario: $3: the database holds $1, expected $2" >&2; return 1; }
  echo "    database: $3 = $1"
}

# One step; $1 is the step, $2 the rest of its line. Sets $acted when the step acts on the client.
run_step() {
  local step=$1 rest=$2 words
  # shellcheck disable=SC2206
  words=($rest)
  acted=1
  case "$step" in
    click|rclick|key) client "$step" $rest ;;
    type) client type "$rest" ;;
    chat) client chat "$rest" ;;
    wait)
      acted=
      [ ${#words[@]} -ge 1 ] || { echo "scenario: wait takes <event> [text] [seconds]" >&2; return 1; }
      seconds=60
      case "${words[0]}" in
        system|answer)
          # The text is the rest of the line; a last word that is a number after at least one text
          # word is the seconds, as in recording_wait.sh.
          [ ${#words[@]} -ge 2 ] || { echo "scenario: wait ${words[0]} takes <text> [seconds]" >&2; return 1; }
          after=${rest#"${words[0]}"}
          after=${after# }
          last=${words[${#words[@]} - 1]}
          if [ ${#words[@]} -ge 3 ] && [[ $last =~ ^[0-9]+$ ]]; then
            seconds=$last
            after=${after%"$last"}
            after=${after% }
          fi
          client wait "${words[0]}" "$after" "$seconds" ;;
        *)
          [ ${#words[@]} -le 2 ] || { echo "scenario: wait ${words[0]} takes [seconds]" >&2; return 1; }
          client wait "${words[0]}" "${words[1]:-60}" ;;
      esac ;;
    shot) ;;
    create)
      [ ${#words[@]} -eq 3 ] || { echo "scenario: create takes <0|1|9> <first> <last>" >&2; return 1; }
      case "${words[0]}" in
        0) client click create-none ;;
        1) client click create-one ;;
        9) client click create-nine ;;
        *) echo "scenario: create knows the rows under 0, 1 and 9 characters" >&2; return 1 ;;
      esac
      # Each page of the creation screens is a choice and then Next; the client draws the next page
      # after a moment and sends nothing the recording shows, so a page has a fixed settle time
      # (the part 7 sitting waited 3 s; 2 s is the guess here). Customize is passed with Next alone.
      page_settle
      for choice in veteran human warrior soldier; do
        client click "$choice"
        client click next
        page_settle
      done
      client click next
      page_settle
      client click first-name
      client type "${words[1]}"
      client click last-name
      client type "${words[2]}"
      client click enter-game
      client wait world 90 ;;
    enter)
      [ ${#words[@]} -eq 2 ] || { echo "scenario: enter takes <n> <count>, the list position and the list's length" >&2; return 1; }
      client click "row-${words[0]}/${words[1]}"
      page_settle
      client click enter-game
      client wait world 90 ;;
    give)
      [ ${#words[@]} -ge 1 ] && [ ${#words[@]} -le 2 ] || { echo "scenario: give takes <item2_id> [count]" >&2; return 1; }
      client chat "!item ${words[0]} ${words[1]:-1}"
      client wait answer gave 30 ;;
    use) client key 0x2D ;;
    go)
      client chat "!go $rest"
      client wait answer "moved to world" 60 ;;
    summon) client chat "!summon $rest" ;;
    camp)
      client chat "/camp"
      client wait select 60 ;;
    delete)
      [ ${#words[@]} -ge 3 ] || { echo "scenario: delete takes <n> <count> <name>" >&2; return 1; }
      client click "row-${words[0]}/${words[1]}"
      page_settle
      client click "delete-${words[1]}"
      page_settle
      client click delete-name
      client type "${rest#* * }"
      client click delete-confirm
      client wait deleted 30 ;;
    expect-item)
      acted=
      [ ${#words[@]} -ge 3 ] || { echo "scenario: expect-item takes <item2_id> <stack> <name>" >&2; return 1; }
      [[ ${words[0]} =~ ^[0-9]+$ && ${words[1]} =~ ^[0-9]+$ ]] || { echo "scenario: expect-item takes numbers first" >&2; return 1; }
      name=${rest#* }
      name=${name#* }
      held=$(play_query "select coalesce(sum(i.stack_count), 0) from character_item i join character c using (character_id) where lower(c.name) = lower(:'name') and i.item2_id = :item" -v "name=$name" -v "item=${words[0]}") || return 1
      expect_equal "${held:-0}" "${words[1]}" "item ${words[0]} of $name" ;;
    expect-world)
      acted=
      [ ${#words[@]} -ge 2 ] || { echo "scenario: expect-world takes <world_id> <name>" >&2; return 1; }
      name=${rest#* }
      place=$(play_query "select coalesce(max(world_id), -1) from character where lower(name) = lower(:'name')" -v "name=$name") || return 1
      expect_equal "${place:-}" "${words[0]}" "world of $name" ;;
    expect-deleted)
      acted=
      [ ${#words[@]} -ge 1 ] || { echo "scenario: expect-deleted takes <name>" >&2; return 1; }
      found=$(play_query "select count(*) from character where lower(name) = lower(:'name')" -v "name=$rest") || return 1
      expect_equal "${found:-}" 0 "characters named $rest" ;;
    *) echo "scenario: unknown step $step" >&2; return 1 ;;
  esac
}

started=$SECONDS
number=0
# The file is read on its own descriptor: client.sh and screenshot.sh run ssh, which reads standard
# input and would take the rest of the file (the first live run stopped after step 1).
while IFS= read -r line <&3 || [ -n "$line" ]; do
  line=${line%$'\r'}
  case "$line" in ''|'#'*) continue ;; esac
  number=$((number + 1))
  step=${line%% *}
  rest=
  if [ "$step" != "$line" ]; then rest=${line#* }; fi
  begin=$SECONDS
  echo "[$number] $line"
  acted=
  if ! run_step "$step" "$rest"; then
    echo "scenario: step $number failed after $((SECONDS - begin)) s: $line" >&2
    exit 1
  fi
  take_shot=
  if [ -n "$acted" ] && [ -n "$shots" ]; then take_shot=1; fi
  if [ "$step" = shot ]; then take_shot=1; fi
  if [ -n "$take_shot" ] && [ -z "$dry" ]; then
    label=${rest// /_}
    label=${label//[^A-Za-z0-9_.-]/}
    "$here/screenshot.sh" "$folder/$(printf '%02d' "$number")-${step}${label:+-${label:0:24}}.jpg" > /dev/null
  fi
  echo "    $((SECONDS - begin)) s"
done 3< "$file"
echo "scenario: $number steps in $((SECONDS - started)) s"
