#!/usr/bin/env bash
# Installs the soak run on this Mac, and is safe to run again:
#
#   1. the scripts of this folder copied to ~/.genesis-prime/soak/bin, and config.sh there with
#      this checkout's origin (the remote the soak's own checkout, ~/.genesis-prime/soak/repository,
#      is cloned and updated from)
#   2. the launchd agent com.genesis-prime.soak, which runs bin/run.sh at load and every 5 minutes,
#      with a PATH that starts with the folders where this shell finds the tools the launcher
#      calls (erl, gleam, git, createdb, dropdb, psql, lsof): launchd's own PATH holds none of
#      Homebrew's keg-only folders, Erlang's among them. A tool this shell cannot find refuses the
#      install.
#
# The soak needs the play service installed first (run.sh sources its lib.sh), and two names
# in ~/.genesis-prime/env.sh that this installer does not make: GENESIS_SOAK_SOURCE_DATABASE
# (a host Postgres database the soak copies; never genesis_play) and GENESIS_SOAK_NEAR (the
# character the bots stand near). Without them run.sh refuses and says which.
#
# Usage: install.sh            installs, or installs again
#        install.sh --remove   unloads the agent and deletes its plist and the installed scripts;
#                              config.sh, the runs and the logs stay
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
home=${GENESIS_HOME:-$HOME/.genesis-prime}
soak=$home/soak
plist=$HOME/Library/LaunchAgents/com.genesis-prime.soak.plist
domain=gui/$(id -u)

case "${1:-}" in
  "") ;;
  --remove)
    launchctl bootout "$domain/com.genesis-prime.soak" 2>/dev/null || true
    rm -f "$plist"
    rm -rf "$soak/bin"
    echo "soak install: the launchd agent is unloaded and removed; $soak/bin is deleted; the runs and logs stay"
    exit 0
    ;;
  *)
    echo "usage: install.sh [--remove]" >&2
    exit 2
    ;;
esac

# The folders of the tools the launcher calls, each once, for the agent's PATH.
tool_path=
for tool in erl gleam git createdb dropdb psql lsof; do
  found=$(command -v "$tool") || {
    echo "soak install: $tool is not on this shell's PATH, so the launchd agent could not find it; put it on the PATH and run the install again" >&2
    exit 1
  }
  case ":$tool_path:" in
    *":$(dirname "$found"):"*) ;;
    *) tool_path=${tool_path:+$tool_path:}$(dirname "$found") ;;
  esac
done

mkdir -p "$soak/bin"
for script in "$here"/*.sh; do
  cp "$script" "$soak/bin/$(basename "$script")"
done
remote=$(git -C "$here" remote get-url origin)
repository=$(printf '%s\n' "$remote" | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##')
printf 'remote=%s\nrepository=%s\n' "'$remote'" "'$repository'" >"$soak/config.sh"
echo "soak install: scripts installed in $soak/bin; the soak's checkout is made from $remote"

mkdir -p "$(dirname "$plist")"
cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.genesis-prime.soak</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$soak/bin/run.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>300</integer>
  <key>EnvironmentVariables</key>
  <dict><key>PATH</key><string>$tool_path:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StandardOutPath</key><string>$home/soak.launchd.log</string>
  <key>StandardErrorPath</key><string>$home/soak.launchd.log</string>
</dict>
</plist>
EOF
launchctl bootout "$domain/com.genesis-prime.soak" 2>/dev/null || true
launchctl bootstrap "$domain" "$plist"
echo "soak install: launchd agent loaded: $plist"
