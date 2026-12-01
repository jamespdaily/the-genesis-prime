#!/usr/bin/env bash
# Waits for something the server's recording shows, instead of a fixed sleep. Needs no PC.
#
#   recording_wait.sh mark                  notes how far the newest game connection's recording
#                                           has got; client.sh runs it before each action it sends
#   recording_wait.sh wait <event> [text] [seconds]
#                                           polls until the event is in the recording after the mark
#                                           (the whole recording when there is no mark, or the
#                                           connection is a newer one than the mark's), at most
#                                           <seconds> (default 60); prints the event's line and the
#                                           seconds waited, or the last server lines seen and fails
# Events:
#   world             the server sent EnterWorld: the character is in the world
#   select            the server sent CharacterList: the client is at character select (at the start,
#                     and after a camp)
#   system <text>     the server sent a System channel chat line (ChatLine, channel type 2: the
#                     ChatChannel table's row 2) that contains <text>
#   answer <text>     the same line, for the answer of a development command (!item, !go, !summon)
#   deleted           the server sent delete_character_result with DeleteOk: a character was deleted
# <text> comes before <seconds>; world, select and deleted take only <seconds>.
# A dump that fails (the checkout does not build, the file is refused) ends the wait at once with
# the dump's own message and exit 1.
#
# The recording is the newest `genesis_prime.connection.connection-*.jsonl` under ~/.genesis-prime/sittings
# (GENESIS_SITTINGS_DIR), the folder the play server's container writes; a sitting being written is
# read up to its last whole line (src/genesis_prime/root/sitting.gleam). It is read through
# `gleam run -m tools/recording_dump`, whose start costs a few seconds, so the dump is read
# again only when the file has grown; the poll sleeps 1 s between looks. The mark is the file and
# the sequence number of its last line, in $home/recording.mark (GENESIS_HOME beside env.sh).
set -euo pipefail

home=${GENESIS_HOME:-$HOME/.genesis-prime}
sittings=${GENESIS_SITTINGS_DIR:-$home/sittings}
mark_file=$home/recording.mark
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)

usage() { sed -n '2,24p' "$0" >&2; exit 2; }

# The newest game connection recording, empty when there is none.
newest_recording() {
  ls -t "$sittings"/*/genesis_prime.connection.connection-*.jsonl 2> /dev/null | head -n 1 || true
}

# The sequence number of the recording's last whole line.
last_sequence() {
  tail -n 1 "$1" | sed -n 's/^{"sequence":\([0-9]*\).*/\1/p'
}

# Prints the first line of the dump $1 after sequence $2 that shows the event.
find_event() {
  printf '%s\n' "$1" | awk -v from="$2" -v event="$event" -v text="$text" '
    $1 ~ /^[0-9]+$/ && $1 + 0 > from && index($0, "server→client") {
      if (event == "world" && index($0, " enter_world ")) { print; exit }
      if (event == "deleted" && index($0, " delete_character_result ") && index($0, "result: DeleteOk")) { print; exit }
      if (event == "select" && index($0, " character_list ")) { print; exit }
      if ((event == "system" || event == "answer") && index($0, " chat_line ChatLine(channel_type: 2,") && index($0, text)) { print; exit }
    }' | cut -c1-200 || true
}

command=${1:-}
case "$command" in
  mark)
    [ $# -eq 1 ] || usage
    file=$(newest_recording)
    mkdir -p "$home"
    if [ -n "$file" ]; then
      echo "$file $(last_sequence "$file")" > "$mark_file.tmp"
    else
      : > "$mark_file.tmp"
    fi
    mv "$mark_file.tmp" "$mark_file" ;;
  wait)
    event=${2:-}
    text=
    case "$event" in
      world|select|deleted) [ $# -ge 2 ] && [ $# -le 3 ] || usage; seconds=${3:-60} ;;
      system|answer) [ $# -ge 3 ] && [ $# -le 4 ] || usage; text=$3; seconds=${4:-60} ;;
      *) usage ;;
    esac
    [[ $seconds =~ ^[1-9][0-9]{0,3}$ ]] || usage
    marked_file=
    marked_sequence=0
    if [ -s "$mark_file" ]; then read -r marked_file marked_sequence < "$mark_file"; fi
    dump_errors=$(mktemp)
    trap 'rm -f "$dump_errors"' EXIT
    start=$SECONDS
    seen_size=-1
    seen_file=
    last=
    file=
    while :; do
      file=$(newest_recording)
      if [ -n "$file" ]; then
        from=0
        if [ "$file" = "$marked_file" ]; then from=$marked_sequence; fi
        size=$(wc -c < "$file" | tr -d ' ')
        if [ "$size" != "$seen_size" ] || [ "$file" != "$seen_file" ]; then
          seen_size=$size
          seen_file=$file
          if ! dump=$(cd "$root" && scripts/workflow/with_env gleam run -m tools/recording_dump -- "$file" 2> "$dump_errors"); then
            echo "recording_wait: the recording dump of $file failed:" >&2
            cat "$dump_errors" >&2
            exit 1
          fi
          found=$(find_event "$dump" "$from")
          if [ -n "$found" ]; then
            echo "$event seen after $((SECONDS - start)) s: $found"
            exit 0
          fi
          last=$(printf '%s\n' "$dump" | awk -v from="$from" '$1 ~ /^[0-9]+$/ && $1 + 0 > from && index($0, "server→client") && $0 !~ / (pong|unit_[a-z_]+|item_added) /' | tail -n 3 | cut -c1-160 || true)
        fi
      fi
      if [ $((SECONDS - start)) -ge "$seconds" ]; then
        echo "recording_wait: no $event${text:+ \"$text\"} in ${file:-any recording} after $seconds s; the last server lines:" >&2
        printf '%s\n' "$last" >&2
        exit 1
      fi
      sleep 1
    done ;;
  *) usage ;;
esac
