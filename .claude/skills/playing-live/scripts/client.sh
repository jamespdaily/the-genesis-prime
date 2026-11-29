#!/usr/bin/env bash
# Starts the WildStar client on the PC in the person's session, types into it and closes it, without
# moving focus: Jim may be using the PC. Only click, rclick, chat and key <scan>, in takeover mode, take the focus and the mouse or keyboard.
#
#   client.sh start [--type-login]   starts the client hidden and logged in from its command line;
#                                    with --type-login, without an account or password
#   client.sh type <text>            posts each character of <text> as WM_CHAR to the client's window;
#                                    a Tab (\t) or Enter (\r) in the text is posted as that key, so a
#                                    whole login is one call: client.sh type $'<account>\t<password>\r'
#   client.sh key tab|enter          posts WM_CHAR 0x09 or 0x0D
#   client.sh key <scan> [ms] --pc-free  takeover mode: brings the client's window forward and holds
#                                    the key with that hardware scan code (0xNN, or 0xE0NN for an
#                                    extended key; NN from 01 to 7F) for ms milliseconds (a whole
#                                    number from 1 to 10000, 50 when left out), then releases it;
#                                    refuses without --pc-free (or GENESIS_PC_FREE=1) and fails,
#                                    releasing the key at once, when the client loses the front
#                                    during the hold. Tab 0x0F, 1 0x02, W 0x11, A 0x1E, Escape 0x01
#   client.sh chat <text> --pc-free  takeover mode, one remote task: presses Enter by its scan code
#                                    (0x1C, which opens the chat box), then posts <text> and a Return
#                                    as WM_CHAR, so a chat line or a development command (!item 14838
#                                    3, /camp) is one call; <text> is 1 to 200 characters on one line
#   client.sh wait <event> [text] [seconds]  waits, with no PC, until the server's recording shows the
#                                    event after the last action (world, select, system <text>,
#                                    answer <text>): recording_wait.sh's header lists them
#   client.sh click <x> <y> --pc-free  takeover mode: brings the client's window forward, moves the real
#                                    mouse to the client point (x, y) and clicks the left button there;
#                                    refuses without --pc-free (or GENESIS_PC_FREE=1 in the environment)
#   client.sh click <target> --pc-free  the same at a named point of the 3840x2160 client: enter-game,
#                                    create-none and create-one (the create row with no or one
#                                    character), create-nine (the create row under nine characters),
#                                    row-<n>/<count> (the n-th of <count> characters, 1 to 14), next, novice,
#                                    veteran, human, warrior, soldier, randomize, first-name,
#                                    last-name, welcome-close, holocrypt, delete-<count>, delete-name,
#                                    delete-confirm
#   client.sh rclick <x> <y> --pc-free  and
#   client.sh rclick <target> --pc-free  the same as click, with the right button: a creature's
#                                    interact, a bag item's use
#   client.sh stop                   closes the client this script started
#
# Needs GENESIS_PLAY_PC (user@host), GENESIS_PLAY_ADDRESS (the server host the client is pointed
# at) and GENESIS_PLAY_CLIENT_DIR (the client's install folder, for example C:\WildStar-HD; the
# program is <dir>\Client64\WildStar64.exe) for start, and GENESIS_PLAY_ACCOUNT and
# GENESIS_PLAY_PASSWORD for start without --type-login, read from ~/.genesis-prime/env.sh when it
# is there. start and type run a script on the PC (genesis-start.ps1, genesis-input.ps1) through a
# hidden scheduled task (GenesisClient, GenesisInput), by pc.sh; the task and the files it copied
# are always deleted. start refuses, in the script and before it launches anything, when any
# WildStar64 process runs, and saves the client's pid and start time in client.pid beside env.sh.
# start also takes the live lock (live_lock.sh) before it touches the PC, so no run and no second
# start can use the PC's client meanwhile: it refuses, naming the owner, while another holder has it.
# Inside a run (session.sh passes the lock's token to the client.sh it runs) the run's lock stands.
# Outside one, the lock is the start's own and stays until client.sh stop releases it, since the
# client it started runs on; a start that fails without recording a client gives it back.
# session.sh --recover stops such a client and releases the lock.
# type, key, click, rclick and stop act only on the process with that pid, that name and that start time, so
# a reused pid never reaches another client; with no client recorded, type, key, chat, click and rclick refuse.
# Each of start, type, key, chat, click and rclick first notes the end of the newest game recording
# (recording_wait.sh mark), which wait reads from.
# click and rclick run genesis-click.ps1 (task GenesisClick; rclick sends right as the fifth input
# line where click sends left) and key with a scan code runs genesis-key.ps1 (task
# GenesisKey); they are the commands that move focus: the client reads the real cursor for its
# pointer (fact 0x1403f3790), so a posted click never reaches it, and reads in-world keys by scan
# code only while it is in front (genesis-key.ps1's header), so a posted key never reaches them. Both
# check their arguments and --pc-free or GENESIS_PC_FREE=1 before they touch the PC. The key task's
# limit is 30 s plus the hold, and genesis-key.ps1 releases the key in a finally block, so the key is
# up whenever the task ends, short of a kill, which the limit keeps from falling in the hold.
set -euo pipefail

usage() { sed -n '5,38p' "$0" >&2; exit 2; }

command=${1:-}
# wait reads the server's recording and needs no PC, no lock and no client.
if [ "$command" = wait ]; then
  exec "$(dirname "$0")/recording_wait.sh" "$@"
fi
# rclick is click with the right button: the arity, numeric and --pc-free checks below are click's.
button=left
if [ "$command" = rclick ]; then
  button=right
  command=click
  set -- click "${@:2}"
fi
case "$command" in
  start) [ $# -eq 1 ] || { [ $# -eq 2 ] && [ "$2" = --type-login ]; } || usage ;;
  type) [ $# -eq 2 ] || usage ;;
  key)
    case "${2:-}" in
      tab|enter)
        [ $# -eq 2 ] || usage
        if [ "$2" = tab ]; then text=$'\t'; else text=$'\r'; fi ;;
      *)
        # Takeover: key <scan> [ms] [--pc-free]. A scan code's low byte is a make code, 01 to 7F; the
        # high bit marks a release, which the script sends itself.
        [[ ${2:-} =~ ^0[xX]([eE]0)?([0-7][0-9a-fA-F])$ ]] || usage
        scan_code=$((16#${BASH_REMATCH[2]}))
        [ "$scan_code" -ge 1 ] || usage
        if [ -n "${BASH_REMATCH[1]}" ]; then scan_code=$((scan_code + 0xE000)); fi
        hold=50
        pc_free=${GENESIS_PC_FREE:-}
        rest=("${@:3}")
        if [ ${#rest[@]} -gt 0 ] && [ "${rest[${#rest[@]}-1]}" = --pc-free ]; then
          pc_free=1
          unset 'rest[${#rest[@]}-1]'
        fi
        if [ ${#rest[@]} -eq 1 ]; then
          { [[ ${rest[0]} =~ ^[1-9][0-9]{0,4}$ ]] && [ "${rest[0]}" -le 10000 ]; } || usage
          hold=${rest[0]}
        elif [ ${#rest[@]} -gt 1 ]; then
          usage
        fi
        if [ "$pc_free" != 1 ]; then
          echo "client: key with a scan code takes the PC's focus and keyboard; it runs only with --pc-free or GENESIS_PC_FREE=1, when the PC is free" >&2
          exit 1
        fi
        command=press ;;
    esac ;;
  chat)
    # chat <text> [--pc-free]: the key is Enter, 0x1C, held 50 ms; the gate is key's.
    chat_text=${2:-}
    { [ $# -eq 2 ] || { [ $# -eq 3 ] && [ "$3" = --pc-free ]; }; } || usage
    [[ -n $chat_text && ${#chat_text} -le 200 && $chat_text != *[$'\n\r\t']* ]] || usage
    if [ $# -ne 3 ] && [ "${GENESIS_PC_FREE:-}" != 1 ]; then
      echo "client: chat takes the PC's focus and keyboard; it runs only with --pc-free or GENESIS_PC_FREE=1, when the PC is free" >&2
      exit 1
    fi
    scan_code=$((0x1C))
    hold=50 ;;
  click)
    # Points read from screenshots of the client at 3840x2160 (a 1280 screenshot's point times 3).
    case "${2:-}" in
      enter-game) point='1920 2076' ;;
      create-none) point='315 897' ;;
      create-one) point='315 1011' ;;
      next) point='3720 2046' ;;
      novice) point='1554 1095' ;;
      veteran) point='2292 1095' ;;
      human) point='810 1350' ;;
      warrior) point='1245 1425' ;;
      soldier) point='1248 1275' ;;
      randomize) point='180 795' ;;
      first-name) point='1755 1986' ;;
      last-name) point='2115 1986' ;;
      create-nine) point='312 1514' ;;
      welcome-close) point='2695 509' ;;
      holocrypt) point='1776 336' ;;
      delete-[1-9]|delete-1[0-4])
        # The Delete button under a list of <count> characters: y 1622 under 9 and 1680 under 10
        # (the part 7 sitting's screenshots; only those two counts are measured), and a straight
        # line, 58 px lower for each character more, is the guess for 1 to 14.
        point="94 $((1622 + 58 * (${2#delete-} - 9)))" ;;
      delete-name) point='1915 1948' ;;
      delete-confirm) point='1915 2016' ;;
      row-[1-9]/[1-9]|row-[1-9]/1[0-4]|row-1[0-4]/1[0-4])
        # row-<n>/<count>: the n-th of <count> characters. The list is centred, so its first row
        # is half a row (56 px) higher for each character more: y 494 under 9 and 439 under 10
        # (the part 7 sitting's screenshots; only those two counts are measured, the others are a
        # guess along the same line); rows are 112 px apart.
        n=${2#row-}; count=${n#*/}; n=${n%/*}
        point="312 $((494 - 56 * (count - 9) + 112 * (n - 1)))" ;;
      *) point= ;;
    esac
    if [ -n "$point" ]; then
      set -- click $point "${@:3}"
    fi
    [ $# -eq 3 ] || { [ $# -eq 4 ] && [ "$4" = --pc-free ]; } || usage
    [[ $2 =~ ^[0-9]+$ && $3 =~ ^[0-9]+$ ]] || usage
    if [ $# -eq 3 ] && [ "${GENESIS_PC_FREE:-}" != 1 ]; then
      echo "client: click and rclick take the PC's focus and mouse; it runs only with --pc-free or GENESIS_PC_FREE=1, when the PC is free" >&2
      exit 1
    fi ;;
  stop) [ $# -eq 1 ] || usage ;;
  *) usage ;;
esac

tool=client
. "$(dirname "$0")/pc.sh"
. "$(dirname "$0")/live_lock.sh"
client_before=
# A start that took the lock and recorded no client gives it back, as pc.sh ends the script.
before_finish() {
  if [ -n "$lock_token" ] && [ "$1" -ne 0 ] && [ "$(cat "$state" 2> /dev/null || true)" = "$client_before" ]; then
    lock_release "$lock_token"
  fi
}
case "$command" in
  type|key|press|chat|click|stop) lock_allows_client_use || exit 1 ;;
esac
case "$command" in
  type|key|press|chat|click) "$(dirname "$0")/recording_wait.sh" mark ;;
esac
if [ "$command" = start ]; then
  : "${GENESIS_PLAY_ADDRESS:?set GENESIS_PLAY_ADDRESS (the server host the client is pointed at, an address on the PC network) in ~/.genesis-prime/env.sh}"
  : "${GENESIS_PLAY_CLIENT_DIR:?set GENESIS_PLAY_CLIENT_DIR (the client install folder, for example C:\\WildStar-HD) in ~/.genesis-prime/env.sh}"
  if [ $# -eq 1 ]; then
    : "${GENESIS_PLAY_ACCOUNT:?set GENESIS_PLAY_ACCOUNT (the account to log in) in ~/.genesis-prime/env.sh}"
    : "${GENESIS_PLAY_PASSWORD:?set GENESIS_PLAY_PASSWORD (the account password) in ~/.genesis-prime/env.sh}"
  fi
  lock_for_client_start || exit 1
  # The mark moves only once this start holds the live lock, so a refused start leaves the holder's mark.
  "$(dirname "$0")/recording_wait.sh" mark
  if [ -n "$lock_token" ]; then
    client_before=$(cat "$state" 2> /dev/null || true)
    lock_set client_before "$client_before" client_touched 1
  fi
fi

# Saves the pid and start time that genesis-start.ps1 reported in $result.
save_state() {
  pid=${result#pid=}; pid=${pid%% *}
  started=${result#*start=}; started=${started%% *}
  [[ $pid =~ ^[0-9]+$ && $started =~ ^[0-9]+$ ]] || { echo "client: the start result has no pid and start time: $result" >&2; exit 1; }
  mkdir -p "$home"
  echo "$pid $started" > "$state"
}

# Posts the text in $1 to the client's window.
send_input() {
  read_state
  printf '%s\n%s\n%s' "$pid" "$started" "$1" > "$pc_tmp/input"
  run_task GenesisInput genesis-input.ps1 genesis-input-result.txt 30 "$pc_tmp/input"
  case "$result" in
    typed=*) echo "$result" ;;
    *) echo "client: $result" >&2; exit 1 ;;
  esac
}

# Clicks the client point $1, $2 with the real mouse and the button $3, left or right (takeover mode, checked above).
send_click() {
  read_state
  printf '%s\n%s\n%s\n%s\n%s' "$pid" "$started" "$1" "$2" "$3" > "$pc_tmp/click"
  run_task GenesisClick genesis-click.ps1 genesis-click-result.txt 30 "$pc_tmp/click"
  case "$result" in
    clicked=*) echo "$result" ;;
    *) echo "client: $result" >&2; exit 1 ;;
  esac
}

# Holds the key with scan code $1 (0xE000 added for an extended key) for $2 ms (takeover mode, checked above),
# then types the text $3 when there is one.
send_key() {
  local typed=${3:-}
  read_state
  printf '%s\n%s\n%s\n%s' "$pid" "$started" "$1" "$2" > "$pc_tmp/key"
  if [ $# -ge 3 ]; then printf '\n%s' "$3" >> "$pc_tmp/key"; fi
  # The task's limit is the 30 s every script gets plus the hold, rounded up, plus 30 ms for each
  # character of the text and its Return: run_task ends a task that passes its limit, and an ended
  # PowerShell never releases the key.
  run_task GenesisKey genesis-key.ps1 genesis-key-result.txt $((30 + ($2 + 999) / 1000 + (${#typed} + 1) * 30 / 1000 + 1)) "$pc_tmp/key"
  case "$result" in
    pressed=*) echo "$result" ;;
    *) echo "client: $result" >&2; exit 1 ;;
  esac
}

case "$command" in
  start)
    # run_task calls this when the start moved the person's focus: the client runs, so it is recorded.
    on_focus_lost() {
      save_state
      echo "client: the client (pid $pid) still runs, close it with client.sh stop" >&2
    }
    { printf '%s\n%s\n' "$GENESIS_PLAY_CLIENT_DIR" "$GENESIS_PLAY_ADDRESS"
      [ $# -eq 2 ] || printf '%s\n%s\n' "$GENESIS_PLAY_ACCOUNT" "$GENESIS_PLAY_PASSWORD"
    } > "$pc_tmp/args"
    run_task GenesisClient genesis-start.ps1 genesis-start.txt 90 "$pc_tmp/args"
    case "$result" in
      pid=*) ;;
      *) echo "client: $result" >&2; exit 1 ;;
    esac
    echo "$result"
    save_state ;;
  type) send_input "$2" ;;
  key) send_input "$text" ;;
  press) send_key "$scan_code" "$hold" ;;
  chat) send_key "$scan_code" "$hold" "$chat_text" ;;
  click) send_click "$2" "$3" "$button" ;;
  stop)
    read_state
    # On the PC in one call: the process must be WildStar64 with the recorded start time, or it is
    # not our client (the pid was reused) and nothing is touched. The process is ended outright: a
    # close asked from the ssh session cannot reach a window in the person's session (taskkill
    # without /F answers that the process can only be terminated forcefully).
    out=$(on_pc_ps_try "\$p = Get-Process -Id $pid -ErrorAction SilentlyContinue
if (-not \$p -or \$p.ProcessName -ne 'WildStar64' -or \$p.StartTime.ToFileTimeUtc() -ne $started) { 'gone' }
else {
  \$p.Kill()
  if (-not \$p.WaitForExit(5000)) { throw 'it is still running after the kill' }
  'closed'
}")
    case "$out" in
      closed) rm -f "$state"; lock_release_client; echo "client $pid is closed" ;;
      gone) rm -f "$state"; lock_release_client; echo "client $pid was not running; nothing was changed" ;;
      *) echo "client: the PC answered $out; WildStar64 $pid was not confirmed closed" >&2; exit 1 ;;
    esac ;;
esac
