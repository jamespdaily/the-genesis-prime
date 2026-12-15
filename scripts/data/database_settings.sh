#!/usr/bin/env bash
# Prints the statements that give a copy of a database the settings the source carries of its own,
# one `alter database "COPY" set name=value;` per setting. CREATE DATABASE ... TEMPLATE and pg_dump
# do not copy them, and the tables are found through the `search_path` that 0086_named_schemas
# sets, so each place that copies a database pipes these statements into a psql on the copy's
# server. A value is written as the catalog keeps it, which `set` takes when it is a bare word or a
# comma list of them, as `search_path` is, the only setting a database carries today; a value that
# needs quotes (`TimeZone=America/New_York`) makes its statement fail, and psql stops there.
#
# Usage: scripts/data/database_settings.sh SOURCE COPY
#
# SOURCE is on the Postgres PGHOST, PGPORT and PGUSER name (psql's own environment); COPY is the
# database the statements are for, on whichever server they are run. Prints nothing for a source
# with no setting of its own.

set -u

if [ $# -ne 2 ]; then
  echo "usage: scripts/data/database_settings.sh SOURCE COPY" >&2
  exit 2
fi

psql -X -q -At -v ON_ERROR_STOP=1 -v "source=$1" -v "copy=$2" -d postgres <<'SQL'
select format('alter database %I set %s;', :'copy', s.setting)
from (
  select unnest(setconfig) as setting, setdatabase, setrole from pg_db_role_setting
) s
join pg_database d on d.oid = s.setdatabase
where d.datname = :'source' and s.setrole = 0
order by s.setting;
SQL
