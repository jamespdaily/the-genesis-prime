#!/usr/bin/env bash
# The client's data for CI's full check, kept in the private repository
# <owner>/genesis-client-data and read by CI with a read-only deploy key.
#
#   scripts/data/client_data.sh publish          Jim's command, run once at his terminal, and again
#                                       whenever the extractor or the client's data changes
#   scripts/data/client_data.sh pack DIR         writes the files CI needs into the empty folder DIR
#   scripts/data/client_data.sh fetch REPO DIR   clones the published data of the GitHub repository REPO
#                                       (owner/name) into the new folder DIR, for CI
#   scripts/data/client_data.sh unpack DIR [HOME]  checks DIR's stamp, then unpacks it under HOME
#                                       (default $HOME) in the layout ./check reads
#   scripts/data/client_data.sh key CODE DATA    the last part of publish: gives CI its read-only key to the
#                                       repository DATA when CODE's secret or DATA's key is missing
#
# What is packed, from this machine's settings (scripts/setup/environment.sh, so env.sh):
#   tables        every file of $GENESIS_TABLE_DIR (scripts/setup/extract_tables.py fills it)
#   client-files  en-US.bin of the client-files folder (client_files.py extract fills it)
#   client        Client64/WildStar64.exe and Patch/*.index of the client $WILDSTAR_CLIENT_EXE names
#   world-data    every file of $GENESIS_WORLD_DATA
#   terrain       every file of $GENESIS_TERRAIN_DIR, the ground files scripts/data/terrain_extract.py
#                 writes (about 150 MB, 53 MB packed): the content load reads them at start, and a
#                 replay of a sitting that recorded a manifest of its content reads them again
# Each is a gzip tar split into files of 45 MiB (GitHub warns at 50 MB), named
# <part>.tgz.aa, .ab and so on. STAMP holds the SHA-256 of each Patch/*.index packed: the
# tables and en-US.bin are the client's own bytes, each checked against the SHA-1 its index
# holds, so the indexes decide the data and the extractors' code does not. pack refuses a
# client-files folder that client_files.py check does not call current.
#
# unpack puts the parts at $HOME/.genesis-prime/{tables,client-files,client,world-data,terrain},
# where ./check finds the tables and the client files by default, and the tests that read the ground look there when GENESIS_TERRAIN_DIR is not set; CI names the
# client's exe ($HOME/.genesis-prime/client/Client64/WildStar64.exe) and the world data. It refuses, naming
# `scripts/data/client_data.sh publish`, when the unpacked Patch/*.index files are not the ones STAMP
# lists, or one is of another build than scripts/setup/extract_tables.py's TARGET_BUILD, the
# build the server is written for (the setup check holds the same pin, and CI's check also
# compares the exe with its pinned SHA-256).
#
# fetch reads the deploy key from CLIENT_DATA_KEY. GitHub can take the connection and then send nothing (a fetch with
# no limit held a job for 1,770 s, where 99 of 100 set-ups take 40 s in all), so each of three tries is stopped after
# GENESIS_CLIENT_DATA_FETCH_SECONDS (120).
#
# publish packs, creates the private repository when it is missing, pushes the pack as the
# repository's only commit (history is replaced, so old copies do not pile up), and sees that CI
# can read it: one deploy key of the title "CI read-only" and the secret CLIENT_DATA_KEY of this
# repository are kept as they are, since GitHub mails the owner about each new key. When either is
# missing, or there are two such keys, it adds a new read-only key, stores its private half as the
# secret and removes the keys it replaced. To change the key, delete it on GitHub and publish.
# It needs gh logged in with rights to create repositories, deploy keys and secrets.
set -euo pipefail

cd "$(dirname "$0")/../.."
. scripts/setup/sha256.sh

part_size=47185920
parts="client tables client-files world-data terrain"
key_title="CI read-only"
# From https://api.github.com/meta, `ssh_keys`.
github_host_key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"

fail() {
  echo "client_data: $*" >&2
  exit 1
}

# archive OUT NAME FOLDER FILE...: the files of FOLDER as OUT/NAME.tgz.aa, .ab and so on.
archive() {
  local out=$1 name=$2 folder=$3
  shift 3
  [ -d "$folder" ] || fail "$name: no folder $folder"
  COPYFILE_DISABLE=1 tar -czf - --no-xattrs -C "$folder" "$@" | split -b "$part_size" - "$out/$name.tgz."
}

pack() {
  local out=${1:-}
  [ -n "$out" ] || fail "pack needs a folder: scripts/data/client_data.sh pack DIR"
  mkdir -p "$out"
  [ -z "$(ls -A "$out")" ] || fail "$out is not empty"
  # shellcheck source=/dev/null
  . scripts/setup/environment.sh
  [ -n "${GENESIS_TABLE_DIR:-}" ] || fail "GENESIS_TABLE_DIR is not set (GENESIS_NO_CLIENT=1 is)"
  [ -f "${WILDSTAR_CLIENT_EXE:-}" ] || fail "WILDSTAR_CLIENT_EXE names no file"
  [ -d "${GENESIS_WORLD_DATA:-}" ] || fail "GENESIS_WORLD_DATA names no folder"
  [ -d "${GENESIS_TERRAIN_DIR:-}" ] || fail "GENESIS_TERRAIN_DIR names no folder: run scripts/data/terrain_extract.py"
  local files=${GENESIS_CLIENT_FILES_DIR:-${GENESIS_HOME:-$HOME/.genesis-prime}/client-files}
  python3.13 -I .claude/skills/decoding-the-client/scripts/client_files.py check ||
    fail "the client-files folder is not current: run client_files.py extract"
  local root indexes=() index
  root=$(dirname "$(dirname "$WILDSTAR_CLIENT_EXE")")
  for index in "$root"/Patch/*.index; do
    indexes+=("Patch/$(basename "$index")")
  done
  archive "$out" tables "$GENESIS_TABLE_DIR" .
  archive "$out" client-files "$files" en-US.bin
  archive "$out" client "$root" Client64/WildStar64.exe "${indexes[@]}"
  archive "$out" world-data "$GENESIS_WORLD_DATA" .
  archive "$out" terrain "$GENESIS_TERRAIN_DIR" .
  local path
  for path in "${indexes[@]}"; do
    echo "$(sha256 "$root/$path")  $path"
  done >"$out/STAMP"
  echo "packed into $out:"
  ls -l "$out"
}

# check_stamp DIR CLIENT: fails, naming the publishing command, unless the Patch/*.index files
# unpacked into CLIENT are exactly the ones DIR's STAMP lists, with those SHA-256 hashes, and
# each is of the build the server is written for.
check_stamp() {
  local hash path stale=() listed=() other
  [ -f "$1/STAMP" ] || fail "$1 holds no STAMP"
  while read -r hash path; do
    listed+=("$path")
    [ -f "$2/$path" ] && [ "$(sha256 "$2/$path")" = "$hash" ] || stale+=("$path")
    python3.13 -I -c 'import sys
sys.path.insert(0, "scripts/setup")
import extract_tables
build = extract_tables.build_of_index(open(sys.argv[1], "rb").read())[0]
sys.exit(0 if build == extract_tables.TARGET_BUILD else 1)' "$2/$path" 2>/dev/null || stale+=("$path")
  done <"$1/STAMP"
  for other in "$2"/Patch/*.index; do
    case " ${listed[*]} " in *" Patch/$(basename "$other") "*) ;; *) stale+=("Patch/$(basename "$other")") ;; esac
  done
  [ "${#listed[@]}" -gt 0 ] && [ "${#stale[@]}" -eq 0 ] ||
    fail "the client data holds other client indexes than this commit expects (${stale[*]:-none listed}): Jim runs 'scripts/data/client_data.sh publish' at his terminal to pack it again"
}

fetch() {
  local repo=${1:-} dir=${2:-} seconds=${GENESIS_CLIENT_DATA_FETCH_SECONDS:-120} work try
  [ -n "$repo" ] && [ -n "$dir" ] || fail "fetch needs a repository and a folder: scripts/data/client_data.sh fetch REPO DIR"
  [ -n "${CLIENT_DATA_KEY:-}" ] || fail "fetch needs the deploy key in CLIENT_DATA_KEY"
  [ ! -e "$dir" ] || fail "$dir is there already"
  work=$(mktemp -d)
  trap "rm -rf '$work'" EXIT
  (umask 077 && printf '%s\n' "$CLIENT_DATA_KEY" >"$work/key")
  unset CLIENT_DATA_KEY
  echo "github.com $github_host_key" >"$work/known_hosts"
  export GIT_SSH_COMMAND="ssh -i $work/key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$work/known_hosts -o HostKeyAlgorithms=ssh-ed25519 -o ConnectTimeout=20"
  for try in 1 2 3; do
    timeout -k 10 "$seconds" git clone -q --depth 1 "git@github.com:$repo.git" "$dir" && return 0
    echo "client_data: try $try of 3 to fetch $repo failed or passed $seconds s" >&2
    rm -rf "$dir"
  done
  fail "$repo could not be fetched"
}

unpack() {
  local from=${1:-} dest=${2:-$HOME}/.genesis-prime part
  [ -n "$from" ] || fail "unpack needs the packed folder: scripts/data/client_data.sh unpack DIR [HOME]"
  for part in $parts; do
    compgen -G "$from/$part.tgz.*" >/dev/null ||
      fail "the client data holds no $part part: Jim runs 'scripts/data/client_data.sh publish' at his terminal to pack it again"
  done
  for part in $parts; do
    rm -rf "${dest:?}/$part"
    mkdir -p "$dest/$part"
    cat "$from/$part".tgz.* | tar -xzf - -C "$dest/$part"
    [ "$part" != client ] || check_stamp "$from" "$dest/client"
  done
  echo "unpacked into $dest"
}

publish() {
  local work code_repo data_repo
  work=$(mktemp -d)
  trap "rm -rf '$work'" EXIT
  umask 077
  code_repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
  data_repo=${code_repo%%/*}/genesis-client-data
  pack "$work/pack"
  if ! gh repo view "$data_repo" >/dev/null 2>&1; then
    gh repo create "$data_repo" --private --description "The client's data for CI's full check; written by scripts/data/client_data.sh publish"
  fi
  git -C "$work/pack" init -q -b main
  git -C "$work/pack" add .
  git -C "$work/pack" commit -q -m "The client's data"
  git -C "$work/pack" -c credential.helper= -c "credential.helper=!gh auth git-credential" push --force \
    "https://github.com/$data_repo.git" main
  read_key "$code_repo" "$data_repo"
  echo "published $data_repo"
}

# read_key CODE DATA: CI of the repository CODE holds a read-only key to the repository DATA. In a
# shell of its own, whose exit removes the new key's files beside publish's own folder.
read_key() (
  code_repo=${1:-} data_repo=${2:-}
  [ -n "$data_repo" ] || fail "key needs both repositories: scripts/data/client_data.sh key CODE DATA"
  old_keys=$(gh api "repos/$data_repo/keys" --jq ".[] | select(.title == \"$key_title\") | .id")
  secrets=$(gh secret list --repo "$code_repo" --json name --jq '.[].name')
  if [ "$(wc -w <<<"$old_keys")" -eq 1 ] && grep -qx CLIENT_DATA_KEY <<<"$secrets"; then
    echo "CI keeps its read-only key to $data_repo"
    exit 0
  fi
  umask 077
  work=$(mktemp -d)
  trap "rm -rf '$work'" EXIT
  ssh-keygen -q -t ed25519 -N "" -C "$key_title" -f "$work/key"
  gh repo deploy-key add "$work/key.pub" --repo "$data_repo" --title "$key_title"
  gh secret set CLIENT_DATA_KEY --repo "$code_repo" <"$work/key"
  for id in $old_keys; do
    gh api -X DELETE "repos/$data_repo/keys/$id"
  done
  echo "CI's secret CLIENT_DATA_KEY on $code_repo holds a new read-only key to $data_repo"
)

case "${1:-}" in
  pack) pack "${2:-}" ;;
  fetch) fetch "${2:-}" "${3:-}" ;;
  unpack) unpack "${2:-}" "${3:-}" ;;
  publish) publish ;;
  key) read_key "${2:-}" "${3:-}" ;;
  *) fail "usage: scripts/data/client_data.sh pack DIR | fetch REPO DIR | unpack DIR [HOME] | key CODE DATA | publish" ;;
esac
