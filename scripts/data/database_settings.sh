#!/usr/bin/env bash
# Prints the settings a database carries of its own, one `name=value` per line, as
# `alter database "COPY" set <line>` takes them. CREATE DATABASE ... TEMPLATE does not copy them,
# and the tables are found through the `search_path` that 0086_named_schemas sets, so each place
# that copies a database runs one such statement per line for the copy.
#
# Usage: scripts/data/database_settings.sh DATABASE
#
# DATABASE is on the Postgres PGHOST, PGPORT and PGUSER name (psql's own environment). Prints
# nothing for a database with no setting of its own.

set -u

if [ $# -ne 1 ]; then
  echo "usage: scripts/data/database_settings.sh DATABASE" >&2
  exit 2
fi

psql -X -q -At -v ON_ERROR_STOP=1 -v "database=$1" -d postgres <<'SQL'
select unnest(s.setconfig)
from pg_db_role_setting s
join pg_database d on d.oid = s.setdatabase
where d.datname = :'database' and s.setrole = 0
order by 1;
SQL
