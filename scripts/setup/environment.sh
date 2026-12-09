# Sourced by ./check and ./setup-check (POSIX sh), from the repository's folder. Load it in
# any shell that runs the tests outside them (`gleam test`, scripts/workflow/repeat_tests.py):
# `. scripts/setup/environment.sh`; a shell that cannot source it runs `scripts/workflow/with_env <command>`.
# Reads the machine's settings, $GENESIS_HOME/env.sh (GENESIS_HOME defaults to
# ~/.genesis-prime) if it exists. The erl on PATH is the OTP: the setup check refuses
# any version but .tool-versions' (Homebrew's erlang on a Mac, setup-beam in CI).
# Where the client is installed it also names GENESIS_TABLE_DIR, the folder
# scripts/setup/extract_tables.py fills with the client's game tables (default
# $GENESIS_HOME/tables), and GENESIS_TERRAIN_DIR, the folder scripts/data/terrain_extract.py fills
# with the ground files (default $GENESIS_HOME/terrain), and GENESIS_CLIENT_FILES_DIR, the folder
# that holds the client's en-US.bin (default $GENESIS_HOME/client-files), and GENESIS_ORACLE_PYTHON,
# the python of the venv scripts/setup/oracle_venv.sh builds (default $GENESIS_HOME/oracle-venv/bin/python);
# env.sh may set any first.
genesis_home=${GENESIS_HOME:-$HOME/.genesis-prime}
if [ -f "$genesis_home/env.sh" ]; then
  . "$genesis_home/env.sh"
fi
if [ "${GENESIS_NO_CLIENT:-}" != 1 ]; then
  GENESIS_TABLE_DIR=${GENESIS_TABLE_DIR:-$genesis_home/tables}
  export GENESIS_TABLE_DIR
  GENESIS_TERRAIN_DIR=${GENESIS_TERRAIN_DIR:-$genesis_home/terrain}
  export GENESIS_TERRAIN_DIR
  GENESIS_CLIENT_FILES_DIR=${GENESIS_CLIENT_FILES_DIR:-$genesis_home/client-files}
  export GENESIS_CLIENT_FILES_DIR
  GENESIS_ORACLE_PYTHON=${GENESIS_ORACLE_PYTHON:-$genesis_home/oracle-venv/bin/python}
  export GENESIS_ORACLE_PYTHON
fi
# Every VM started from a shell that loaded this file (the test VMs and the development
# servers) keeps each process's message queue off its heap (+hmqd off_heap): the VM's abort
# in major_collection after move_msgs_to_heap is a step only a process with an on-heap
# queue takes. ERL_AFLAGS goes before a command line's own flags, so a VM that names +hmqd
# itself keeps its own: the release (release/vm.args) and the load-run server name
# off_heap too. A child VM (a peer, a port) inherits it.
# The same flags reserve a 2 GiB literal region (+MIscs 2048, in MiB), which ./check's
# literal_region_bytes measures against: the persistent terms of one test run peak at 870 to
# 1,006 MiB, past the 1,024 MiB default's 97% where a VM dies. A person's own +MIscs, later
# in the list, wins.
ERL_AFLAGS="+hmqd off_heap +MIscs 2048${ERL_AFLAGS:+ $ERL_AFLAGS}"
export ERL_AFLAGS
unset genesis_home
