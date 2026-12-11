#!/usr/bin/env bash
# Brings back what the client's own Lua sees of a login: the player's state and the errors the
# addons raised, which the client's log file does not record.
#
#   report.sh install [--with-broken] [--timeline [minutes] | --equip]
#                                      writes the GenesisReport addon to the PC's Addons folder, with
#                                      the names of the addons the PC has installed, and deletes any
#                                      old report; --with-broken also installs GenesisBroken, an addon
#                                      that fails on load, for the check that errors come back;
#                                      --timeline (minutes, a whole number from 1 to 600, 20 when
#                                      left out) puts the addon in timeline mode, for a fight a
#                                      person plays by hand; --equip installs GenesisEquip in
#                                      place of GenesisReport: it asks the client's equip question of
#                                      every id from 1 to the last Item2 id and saves one answer
#                                      string for the character. --timeline and --equip are exclusive,
#                                      and --equip takes no --with-broken.
#   report.sh collect [--by-hand] <folder>
#                                      copies the report back into <folder> (a name that does not
#                                      start with --), converts it to <folder>/report.json and
#                                      prints it; refuses, copying nothing,
#                                      a report that is unfinished or was captured before the client
#                                      that client.sh recorded started. --by-hand is for a timeline
#                                      session the person started, with no client.pid: it accepts the
#                                      report by its own numbers (report_xml.py --save timeline: from this
#                                      install, its entries in time order), keeps the XML and
#                                      report.json in <folder>, and prints <folder>/timeline.txt,
#                                      one line per entry and an end line (when saved, the last
#                                      entry's time, whether the minutes ran out: a save made mid-fight
#                                      shows as one), in place of the JSON
#   report.sh collect --equip <folder>
#                                      copies GenesisEquip's sweep save back into <folder> as the XML and
#                                      report.json (report_xml.py --save equip: the save is finished, made after
#                                      the client started and by the install now on the PC, and is a sweep
#                                      of the right shape), refusing, copying nothing, one that is not
#   report.sh remove                   deletes the addons from the PC
#
# Needs GENESIS_PLAY_PC (user@host), read from ~/.genesis-prime/env.sh when it is there. The addon
# reloads the interface once per entry, so it is installed only for a session and removed after it.
# install and remove refuse, changing nothing, while any WildStar64 process runs: the client reads
# its addons only when the world starts (fact 0x140538fd0), and the person may be playing.
#
# The addon lives in <roaming application data>\NCSOFT\WildStar\Addons\GenesisReport (facts
# 0x1401b41f0, 0x1401b3ba0, 0x140135ad0), which the client scans for user addons. The names come from
# the Folder attribute of each Addon element of ..\Addons.xml, the file the client writes (fact
# 0x1401380c0), and are written to GenesisReportAddons.lua beside the addon, which sweeps each name's
# errors. The report is GenesisReport_0_Acct.xml under ..\AddonSaveData (fact 0x140185f30), found
# with a recursive search since the account part of its path may be empty. The client restores an
# earlier report and saves it again, so its file's write time proves nothing: collect compares the
# report's own nReportedAt (the addon's os.time(), Unix seconds) with the start time in client.pid,
# which client.sh start records, and its bReported flag (set just before the addon's reload). The
# report crosses as base64, since the PC's console would re-encode its text. report_xml.py --save <mode>
# converts it and accepts it by the rule of its mode: one rule for every save (check_saved), and the checks
# a mode adds. The modes differ only in the table below the options.
#
# Timeline mode: install writes GenesisReportTimelineMinutes and GenesisReportInstalledAt (the PC's
# Unix time at the install, read in the same PowerShell call) into GenesisReportAddons.lua, and the
# addon records the player's combat flag and Actuators every second and at each combat event instead
# of one snapshot (the addon's header lists the entry). The client writes the file only when it runs
# the addons' OnSave (facts 0x140539640, 0x1400446d0): on a reload and when the world is torn down.
# The addon asks for a reload when the timeline is its minutes long and 30 s after a fight ends, so
# a person who plays out the fight and waits 30 s has it saved; a person's /reloadui writes it too.
# Whether closing the client's window runs OnSave is not traced, so do not rely on it. collect
# --by-hand reads GenesisReportInstalledAt back from the addon still installed on the PC and
# compares it with the report's nInstalledAt, so a report left by an earlier install is refused.
#
# Equip add-on: install --equip puts GenesisEquip (its own folder, with GenesisEquipOptions.lua holding
# GenesisEquipInstalledAt, the last id of the sweep and the build of the PC's Patch\ClientData.index, which
# the add-on saves as nItem2Build) in place of GenesisReport. Its save is
# GenesisEquip_0_Acct.xml, collected by the same steps as the report's: the XML crosses as base64 and
# report_xml.py accepts it (--save equip) and converts it to JSON. collect --equip reads
# GenesisEquipInstalledAt back from the addon still installed on the PC, as --by-hand does for the
# timeline's. There is no GenesisReport in that session.
set -euo pipefail

usage() { sed -n '5,35p' "$0" >&2; exit 2; }

command=${1:-}
timeline_minutes=
with_broken=no
# What the addon does, which is the kind of save it makes: snapshot (one report of the player's state),
# timeline (install --timeline, collect --by-hand) or equip (install --equip, collect --equip). One mode
# per run; report_xml.py --save takes the mode's name as the kind.
mode=snapshot
case "$command" in
  install)
    shift
    while [ $# -gt 0 ]; do
      case "$1" in
        --with-broken) with_broken=yes ;;
        --timeline)
          [ "$mode" = snapshot ] || usage
          mode=timeline
          timeline_minutes=20
          if [ $# -gt 1 ] && [[ $2 != --* ]]; then
            { [[ $2 =~ ^[1-9][0-9]{0,2}$ ]] && [ "$2" -le 600 ]; } || usage
            timeline_minutes=$2
            shift
          fi ;;
        --equip)
          [ "$mode" = snapshot ] || usage
          mode=equip ;;
        *) usage ;;
      esac
      shift
    done
    [ "$with_broken" = no ] || [ "$mode" != equip ] || usage ;;
  collect)
    if [ $# -eq 3 ] && [ "$2" = --by-hand ]; then
      mode=timeline
      set -- collect "$3"
    elif [ $# -eq 3 ] && [ "$2" = --equip ]; then
      mode=equip
      set -- collect "$3"
    fi
    [ $# -eq 2 ] || usage
    # A folder that starts with -- is a flag in the wrong place (collect --by-hand with no folder).
    [[ $2 != --* ]] || usage ;;
  remove) [ $# -eq 1 ] || usage ;;
  *) usage ;;
esac

# What each mode is: the addon that writes its save and the options file install writes beside it, what
# collect reads to accept the save (reads_start: the client's start, from client.pid; reads_install: the
# install's time, from the options file still on the PC) and says when the save is not there. A mode with
# no entry here stops the script: nothing below falls back to a value.
case "$mode" in
  snapshot)
    save_addon=GenesisReport options_file=GenesisReportAddons.lua reads_start=yes reads_install=no
    missing='the addon writes it when it reloads the interface, about 10 s after the character is in' ;;
  timeline)
    save_addon=GenesisReport options_file=GenesisReportAddons.lua reads_start=no reads_install=yes
    missing='in timeline mode the client writes it on a reload (/reloadui, or 30 s after a fight ends) and when the world is torn down (camp)' ;;
  equip)
    save_addon=GenesisEquip options_file=GenesisEquipOptions.lua reads_start=yes reads_install=yes
    missing='the sweep writes it when it reloads the interface, about 10 s after the character is in' ;;
  *) echo "report: no such mode '$mode'" >&2; exit 2 ;;
esac
addons=("$save_addon")
if [ "$with_broken" = yes ]; then addons+=(GenesisBroken); fi

tool=report
. "$(dirname "$0")/pc.sh"

# Every addon folder this script can put on the PC, which install and remove clear first.
known=(GenesisReport GenesisBroken GenesisEquip)
ps_known=$(printf "'%s', " "${known[@]}")
ps_known=${ps_known%, }

# PowerShell on the PC: $base is the client's per-user folder, and Refuse-When-Running stops the run
# when any WildStar64 process runs.
ps_common='$base = Join-Path ([Environment]::GetFolderPath("ApplicationData")) "NCSOFT\WildStar"
function Refuse-When-Running {
  if (Get-Process WildStar64 -ErrorAction SilentlyContinue) {
    throw "a WildStar64 process runs on the PC; the person may be playing, so nothing was changed"
  }
}'

# Runs the PowerShell text $1 on the PC after ps_common; see on_pc_ps_try.
report_ps() { on_pc_ps_try "$ps_common
$1"; }

case "$command" in
  install)
    out=$(report_ps 'Refuse-When-Running
$base
[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$xml = Join-Path $base "Addons.xml"
if (Test-Path $xml) {
  ([xml](Get-Content -Raw -Encoding UTF8 $xml)).Addons.Addon | ForEach-Object { $_.Folder } | Where-Object { $_ }
}')
    base=$(sed -n 1p <<< "$out")
    installed_at=$(sed -n 2p <<< "$out")
    [[ $installed_at =~ ^[0-9]+$ ]] || { echo "report: the PC gave the time '$installed_at'" >&2; exit 1; }

    # The names the addon sweeps: the PC's installed addons and the ones installed here.
    names=()
    while IFS= read -r name; do
      names+=("$name")
    done < <(printf '%s\n' "$(sed 1,2d <<< "$out")" "${addons[@]}" | sed '/^$/d' | sort -u)

    stage=$pc_tmp/stage
    mkdir -p "$stage"
    for addon in "${addons[@]}"; do cp -R "$pc_dir/$addon" "$stage/$addon"; done
    {
      case "$mode" in
        equip)
          # The sweep ends at the last id of the client's Item2 table: its lookup count (the u64 at offset
          # 72 of the 96-byte header, tbl_file.gleam) is the last id plus one.
          table_dir=$(cd "$pc_dir/../../../.." && . scripts/setup/environment.sh && printf %s "${GENESIS_TABLE_DIR:?the client tables are not set up}")
          last_id=$(python3 -I -c '
import struct, sys
header = open(sys.argv[1], "rb").read(96)
print(struct.unpack_from("<Q", header, 72)[0] - 1)' "$table_dir/Item2.tbl")
          [[ $last_id =~ ^[1-9][0-9]*$ ]] || { echo "report: Item2.tbl gave the last id '$last_id'" >&2; exit 1; }
          # The build of the PC client's own Item2 data: the build of its Patch\ClientData.index, which is
          # where the Mac's tables come from (extract_tables.py), so the verdict can refuse answers of
          # another build.
          : "${GENESIS_PLAY_CLIENT_DIR:?set GENESIS_PLAY_CLIENT_DIR (the client install folder, for example C:\\WildStar-HD) in ~/.genesis-prime/env.sh}"
          index_dir=$pc_tmp/index
          mkdir -p "$index_dir"
          ssh "${options[@]}" "$GENESIS_PLAY_PC" "tar -cf - -C \"$GENESIS_PLAY_CLIENT_DIR\" Patch/ClientData.index" | tar -xf - -C "$index_dir"
          item2_build=$(python3 -I -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("extract_tables", sys.argv[1])
extract_tables = importlib.util.module_from_spec(spec)
spec.loader.exec_module(extract_tables)
build, why = extract_tables.build_of_index(open(sys.argv[2], "rb").read())
if build is None:
    sys.exit("ClientData.index is not an archive index: " + why)
print(build)' "$pc_dir/../../../../scripts/setup/extract_tables.py" "$index_dir/Patch/ClientData.index")
          [[ $item2_build =~ ^[1-9][0-9]*$ ]] || { echo "report: the PC's ClientData.index gave the build '$item2_build'" >&2; exit 1; }
          echo '-- Written by report.sh install --equip: what GenesisEquip does.'
          echo "GenesisEquipInstalledAt = $installed_at"
          echo "GenesisEquipSweepLastId = $last_id"
          echo "GenesisEquipItem2Build = $item2_build"
          summary="GenesisEquip sweeps the ids 1 to $last_id of Item2 build $item2_build (installed at PC Unix time $installed_at)" ;;
        *)
          echo '-- Written by report.sh install: the addons whose errors GenesisReport sweeps.'
          echo 'GenesisReportAddons ='
          echo '{'
          for name in "${names[@]}"; do
            name=${name//\\/\\\\}
            printf '\t"%s",\n' "${name//\"/\\\"}"
          done
          echo '}'
          summary="GenesisReport sweeps ${#names[@]} addon names"
          if [ "$mode" = timeline ]; then
            echo "GenesisReportTimelineMinutes = $timeline_minutes"
            echo "GenesisReportInstalledAt = $installed_at"
            summary+="; it records a timeline of $timeline_minutes minutes (installed at PC Unix time $installed_at)"
          fi ;;
      esac
    } > "$stage/$save_addon/$options_file"

    # One ssh into the PC's cmd.exe: clears the old addons and the old reports (del /S searches the
    # account folders), then unpacks the selected addons from the tar on standard input.
    cmd="mkdir \"$base\\Addons\" 2>NUL"
    saves=
    for name in "${known[@]}"; do
      cmd+=" & rmdir /S /Q \"$base\\Addons\\$name\" 2>NUL"
      saves+=" \"$base\\AddonSaveData\\${name}_*.xml\""
    done
    cmd+=" & del /S /Q$saves >NUL 2>&1 & tar -xf - -C \"$base\\Addons\""
    COPYFILE_DISABLE=1 tar -cf - -C "$stage" "${addons[@]}" | ssh "${options[@]}" "$GENESIS_PLAY_PC" "$cmd" \
      || { echo "report: could not copy the addons to the PC; run report.sh remove" >&2; exit 1; }
    echo "installed ${addons[*]} in $base\\Addons; $summary" ;;

  collect)
    folder=$2
    # The values report_xml.py --save needs of this mode, which only the PC can give.
    report_values=()
    if [ "$reads_start" = yes ]; then
      read_state
      report_values+=("started_unix=$((started / 10000000 - 11644473600))")
    fi
    installed_ps=
    if [ "$reads_install" = yes ]; then
      # The PowerShell also prints the install's time from the addon still on the PC.
      installed_ps='$options = Join-Path $base "Addons\'"$save_addon\\$options_file"'"
$installed = $null
if (Test-Path $options) { $installed = Select-String -Path $options -Pattern "^'"${save_addon}"'InstalledAt = (\d+)$" }
if (-not $installed) { throw "the '"$save_addon\\$options_file"' on the PC has no '"${save_addon}"'InstalledAt; install it with --'"$mode"'" }
$installed.Matches[0].Groups[1].Value'
    fi
    out=$(report_ps '$saved = Join-Path $base "AddonSaveData"
$found = @()
if (Test-Path $saved) { $found = @(Get-ChildItem $saved -Recurse -File -Filter "'"$save_addon"'_0_*.xml") }
if ($found.Count -eq 0) { throw "there is no '"$save_addon"'_0_*.xml under $saved; '"$missing"'" }
if ($found.Count -gt 1) { throw ("more than one report: " + ($found.FullName -join ", ")) }
$found[0].Name
'"$installed_ps"'
[Convert]::ToBase64String([IO.File]::ReadAllBytes($found[0].FullName))')
    name=$(sed -n 1p <<< "$out")
    [[ $name =~ ^${save_addon}_0_[A-Za-z0-9_.-]*\.xml$ ]] || { echo "report: the PC named the report '$name'" >&2; exit 1; }
    xml=$pc_tmp/$name
    sed -n '$p' <<< "$out" | base64 --decode > "$xml"
    if [ "$reads_install" = yes ]; then
      pc_installed_at=$(sed -n 2p <<< "$out")
      [[ $pc_installed_at =~ ^[0-9]+$ ]] || { echo "report: the PC gave the install time '$pc_installed_at'" >&2; exit 1; }
      report_values+=("installed_at=$pc_installed_at")
    fi

    # report_xml.py converts the save and accepts it by the rule of its mode, and prints nothing to the
    # folder when it does not.
    refused() { echo "report: $name is not accepted, so nothing was copied" >&2; exit 1; }
    python3 -I "$pc_dir/report_xml.py" --save "$mode" "$xml" "${report_values[@]}" > "$pc_tmp/report.json" || refused
    if [ "$mode" = timeline ]; then
      python3 -I "$pc_dir/report_xml.py" --lines "$pc_tmp/report.json" "${report_values[@]}" > "$pc_tmp/timeline.txt" || refused
    fi
    mkdir -p "$folder"
    cp "$xml" "$folder/$name"
    cp "$pc_tmp/report.json" "$folder/report.json"
    case "$mode" in
      equip) echo "report: $name accepted ($(wc -c < "$folder/report.json") bytes of JSON)" ;;
      timeline) cp "$pc_tmp/timeline.txt" "$folder/timeline.txt"; cat "$folder/timeline.txt" ;;
      snapshot) cat "$folder/report.json" ;;
    esac ;;

  remove)
    out=$(report_ps "Refuse-When-Running
\$addons = Join-Path \$base 'Addons'
foreach (\$name in $ps_known) {
  \$path = Join-Path \$addons \$name
  if (Test-Path \$path) {
    Remove-Item -Recurse -Force \$path
    \"removed \$path\"
  }
}")
    if [ -z "$out" ]; then echo "no GenesisReport, GenesisBroken or GenesisEquip addon on the PC; nothing was changed"; else echo "$out"; fi ;;
esac
