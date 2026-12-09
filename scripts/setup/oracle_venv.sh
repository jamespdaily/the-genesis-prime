#!/bin/sh
# Builds the venv the client oracle runs in: $GENESIS_HOME/oracle-venv (GENESIS_HOME defaults to
# ~/.genesis-prime, as in scripts/setup/environment.sh, whose default GENESIS_ORACLE_PYTHON is this
# venv's python), from scripts/setup/oracle-requirements.txt alone: unicorn pinned by hash, wheels only.
# The venv is made again each run (`--clear`), so one that holds another version is replaced, not
# patched. Run by hand on a development machine and by CI's client-suite leg; needs Python 3.13 and
# the network (pip's text goes to stderr and its exit code is this script's).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
requirements=$here/oracle-requirements.txt
venv=${GENESIS_HOME:-$HOME/.genesis-prime}/oracle-venv
if ! command -v python3.13 >/dev/null 2>&1; then
  echo "oracle_venv.sh: python3.13 is not on PATH (brew install python@3.13 on a Mac)" >&2
  exit 1
fi
if [ ! -f "$requirements" ]; then
  echo "oracle_venv.sh: $requirements is missing" >&2
  exit 1
fi
python3.13 -m venv --clear "$venv"
"$venv/bin/python" -m pip install --require-hashes --only-binary=:all: --no-deps -r "$requirements"
