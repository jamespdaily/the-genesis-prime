#!/usr/bin/env bash
# Applies the migration files of priv/migrations and the place files of priv/places to
# a database and records each one in its schema_migration table, the one place that does
# either: ./check, the tests' template database and the play database all use it.
#
# Usage: scripts/data/apply_migrations.sh [--without-places | --place NAME] DATABASE
#        scripts/data/apply_migrations.sh --adopt DATABASE
#
# DATABASE is on the Postgres PGHOST, PGPORT and PGUSER name (psql's own
# environment). The first form applies each file, in name order, that the
# database has not recorded: the file and the insert of its name and the
# SHA-256 of its bytes (lower-case hex, the form genesis_prime/platform/migration reads)
# run in one transaction, so a file is applied and recorded, or neither. It
# stops at the first file that fails. A recorded file is skipped by name, even
# when its bytes have changed since: the server at start catches that
# (genesis_prime/platform/readiness). It refuses a database that has tables and no
# schema_migration table, and says to adopt it (a table in any schema counts, not only public's).
# Once 0086_named_schemas ran, the record is migration.schema_migration and the database's
# search_path setting names the schemas, so a plain table name finds it; a database that has the
# record and no setting (a copy made with CREATE DATABASE ... TEMPLATE, which does not copy the
# setting) is refused with the setting named, not built over a second time in public.
#
# A place file, priv/places/NAME.sql, holds the content of one place, insert statements
# and comments, and is recorded as place/NAME. Unlike a migration it is edited in place:
# after the migrations, the first form replaces every place whose file differs from its
# record, removes every place that has a record and no file, and leaves the others. All of
# that is one transaction, which holds the record locked, so a bad file leaves every place
# as it was, and of two runs at once the second waits and finds the places applied. It
# deletes the rows of every place it replaces or removes before it inserts any, so a row may
# move from one file to another: the rows are those of the five tables with a `place`
# column, which an insert leaves to its default, the setting content.place that the script
# sets for each file; the other rows of a place go with its dungeon row. A migration runs on
# a database without the places, whichever it is applied to, so a row may move from a place
# file to a migration: each one's transaction first takes the rows of every place out and
# marks their records stale, and the places go in again after it, also when the run that ran
# it stopped before them. A migration that fails leaves them as they were.
#
# --without-places applies the migrations alone. --place NAME applies that place's file and
# no other place, and removes none. A run that applies places and finds no priv/places is
# refused, since it would otherwise remove every place.
#
# The files are the *.sql files directly in each folder, the set the server reads at start
# (genesis_prime.load_migrations and load_places). Before any file runs, the script refuses
# the whole run when a file's name is not letters, digits and underscores, or when a file
# holds a statement that would break its one transaction: BEGIN, COMMIT, ROLLBACK or START
# TRANSACTION alone in a statement, or, in a migration, CONCURRENTLY (CREATE INDEX
# CONCURRENTLY cannot run in a transaction). It reads a file's lines, not its SQL, so a
# BEGIN, COMMIT or ROLLBACK that is the whole of a line, ended by a semicolon, is refused
# even in a function body.
#
# The second form is for a database made before the record existed (the play
# database): it applies and records 0000_schema_migration.sql, and records the
# four migrations that database already ran (0001 to 0004) by name and hash
# without running them. It refuses a database that already has the record, and
# one where 0004's column is missing, which means those four did not all run.
# Run the first form after it for any newer file. Run it once per such database.

set -u

cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

. scripts/setup/sha256.sh

folder=priv/migrations
places=priv/places
first=0000_schema_migration
adopted="0001_account_and_character 0002_character_list_columns 0003_character_look 0004_character_needs_rename"

usage() {
  echo "usage: scripts/data/apply_migrations.sh [--adopt | --without-places | --place NAME] DATABASE" >&2
  exit 2
}
adopting=no
with_places=yes
only=
case "${1:-}" in
  --adopt)
    adopting=yes
    with_places=no
    shift
    ;;
  --without-places)
    with_places=no
    shift
    ;;
  --place)
    [ $# -ge 2 ] || usage
    only=$2
    shift 2
    ;;
esac
[ $# -eq 1 ] || usage
database=$1

sql() {
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$database" "$@"
}

# insert_of NAME: the statement that records the file of that name.
insert_of() {
  echo "insert into schema_migration (name, sha256) values ('$1', '$(sha256 "$folder/$1.sql")')"
}

# The names of the files of a folder, in the byte order of the name, as the server sorts
# them: the *.sql files one level deep, read NUL-separated so no name is split
# or expanded. The shell cuts each name itself: a process for each would be most of a run.
names=()
while IFS= read -r -d '' file; do
  file=${file##*/}
  names+=("${file%.sql}")
done < <(find "$folder" -maxdepth 1 -type f -name '*.sql' -print0 | LC_ALL=C sort -z)
place_names=()
if [ "$with_places" = yes ]; then
  if [ ! -d "$places" ]; then
    echo "apply_migrations: there is no $places, so every place would be removed; --without-places applies the migrations alone" >&2
    exit 1
  fi
  if [ -n "$only" ] && [ ! -f "$places/$only.sql" ]; then
    echo "apply_migrations: there is no $places/$only.sql" >&2
    exit 1
  fi
  while IFS= read -r -d '' file; do
    file=${file##*/}
    place_names+=("${file%.sql}")
  done < <(find "$places" -maxdepth 1 -type f -name '*.sql' -print0 | LC_ALL=C sort -z)
fi

# A shell that expands an empty array under set -u fails (bash 3.2, macOS), so
# each loop over the names guards its expansion with the same form.
for name in ${names[@]+"${names[@]}"} ${place_names[@]+"${place_names[@]}"}; do
  case "$name" in
    *[!0-9A-Za-z_]*)
      echo "apply_migrations: $name.sql is not a name of letters, digits and underscores" >&2
      exit 1
      ;;
  esac
done

# One search over every file, not one per file: a run's cost must not grow by several processes
# with each migration added.
files=(${names[@]+"${names[@]/#/$folder/}"})
files=(${files[@]+"${files[@]/%/.sql}"})
place_files=(${place_names[@]+"${place_names[@]/#/$places/}"})
place_files=(${place_files[@]+"${place_files[@]/%/.sql}"})
every_file=(${files[@]+"${files[@]}"} ${place_files[@]+"${place_files[@]}"})
if [ ${#every_file[@]} -gt 0 ]; then
  ending=$(grep -Eil '^[[:space:]]*(begin|commit|rollback|start[[:space:]]+transaction)([[:space:]]+(work|transaction))?[[:space:]]*;' "${every_file[@]}" | head -n 1)
  if [ -n "$ending" ]; then
    echo "apply_migrations: $(basename "$ending") holds BEGIN, COMMIT, ROLLBACK or START TRANSACTION; the script runs each file and its record in one transaction, which that would end" >&2
    exit 1
  fi
fi
if [ ${#files[@]} -gt 0 ]; then
  # A comment line that holds the word is no statement.
  concurrent=$(grep -EiH '(^|[^[:alnum:]_])concurrently([^[:alnum:]_]|$)' "${files[@]}" | grep -Ev '^[^:]*:[[:space:]]*--' | head -n 1)
  if [ -n "$concurrent" ]; then
    echo "apply_migrations: $(basename "${concurrent%%:*}") uses CONCURRENTLY, which cannot run inside the one transaction the script runs each file and its record in" >&2
    exit 1
  fi
fi

# find_record: sets has_record from the two places the record has been (public's schema_migration
# before 0086_named_schemas, migration's after it), asked by explicit name so the answer does not
# depend on the setting; refuses a database whose record the connection cannot find by its plain
# name, which is a database whose search_path setting is missing.
find_record() {
  has_record=$(sql -c "select to_regclass('migration.schema_migration') is not null or to_regclass('public.schema_migration') is not null") || exit 1
  if [ "$has_record" = t ]; then
    lost=$(sql -c "select to_regclass('schema_migration') is null") || exit 1
    if [ "$lost" = t ]; then
      echo "apply_migrations: $database has its migration record but no search_path setting, so no table is found by its plain name (CREATE DATABASE ... TEMPLATE does not copy a database's settings); set it from the source database: scripts/data/database_settings.sh SOURCE \"$database\" prints the alter database statements for it, to pipe into psql" >&2
      exit 1
    fi
  fi
}
find_record

if [ "$adopting" = yes ]; then
  if [ "$has_record" = t ]; then
    echo "apply_migrations: $database already has schema_migration; nothing to adopt" >&2
    exit 1
  fi
  has_last=$(sql -c "select exists (select from information_schema.columns where table_name = 'character' and column_name = 'needs_rename')") || exit 1
  if [ "$has_last" != t ]; then
    echo "apply_migrations: $database lacks character.needs_rename, so it did not run 0001 to 0004" >&2
    exit 1
  fi
  statements=(-c "$(insert_of "$first")")
  for name in $adopted; do
    statements+=(-c "$(insert_of "$name")")
  done
  echo "adopting $database: applying $first, recording $adopted"
  sql --single-transaction -f "$folder/$first.sql" "${statements[@]}" || exit 1
  exit 0
fi

if [ "$has_record" != t ]; then
  tables=$(sql -c "select count(*) from information_schema.tables where table_schema not in ('pg_catalog', 'information_schema')") || exit 1
  if [ "$tables" != 0 ]; then
    echo "apply_migrations: $database has tables and no schema_migration; run scripts/data/apply_migrations.sh --adopt $database once" >&2
    exit 1
  fi
fi

# The recorded names, read once, one a line.
recorded=
if [ "$has_record" = t ]; then
  recorded=$(sql -c "select name from schema_migration") || exit 1
fi

# The tables with a `place` column since 0176_place_files; kill_objective has had one since
# 0179_kill_objective_place and soldier_event since 0193_soldier_events.
place_tables="dungeon boss_ability creature_faction spawn"

# delete_places WHICH TABLE...: the statements that delete from each table the rows of the
# places WHICH names, a condition on the column place; the rows of the other dungeon tables go
# with their dungeon row.
delete_places() {
  local which=$1 table
  shift
  for table in "$@"; do
    echo "delete from content.$table where $which;"
  done
}

# Empty where no place is recorded: before 0176_place_files no table has the column. A
# database from before 0179_kill_objective_place or 0193_soldier_events holds no kill step or
# Soldier event of a place, and has no column to find one by.
places_out=
case $'\n'"$recorded" in
  *$'\n'place/*)
    later=$(sql -c "select string_agg(table_name, ' ' order by table_name) from information_schema.columns where table_schema = 'content' and table_name in ('kill_objective', 'soldier_event') and column_name = 'place'") || exit 1
    places_out="$(delete_places "place <> ''" $place_tables $later) update schema_migration set sha256 = repeat('0', 64) where name like 'place/%';"
    ;;
esac

for name in ${names[@]+"${names[@]}"}; do
  case $'\n'"$recorded"$'\n' in
    *$'\n'"$name"$'\n'*) continue ;;
  esac
  echo "applying $name"
  sql --single-transaction ${places_out:+-c "$places_out"} -f "$folder/$name.sql" -c "$(insert_of "$name")" || exit 1
  # The record exists from the first file on; it is looked for again only until then.
  [ "$has_record" = t ] || find_record
done

[ "$with_places" = yes ] || exit 0

# places_statements: the psql script that replaces the changed places and removes the gone
# ones. It is one transaction's work, and reads the record only once it holds its lock.
places_statements() {
  local name hash rows= gone_too= separator=
  local asked=(${place_names[@]+"${place_names[@]}"})
  if [ -n "$only" ]; then
    asked=("$only")
    gone_too=" and false"
  fi
  for name in ${asked[@]+"${asked[@]}"}; do
    hash=$(sha256 "$places/$name.sql") || return 1
    rows="$rows$separator('place/$name', '$hash')"
    separator=', '
  done
  echo "lock table schema_migration in exclusive mode;"
  echo "create temporary table place_file (name text, sha256 text) on commit drop;"
  [ -z "$rows" ] || echo "insert into place_file values $rows;"
  echo "create temporary table place_due on commit drop as select f.name, f.sha256 from place_file f where not exists (select from schema_migration m where m.name = f.name and m.sha256 = f.sha256);"
  echo "create temporary table place_gone on commit drop as select m.name from schema_migration m where m.name like 'place/%' and not exists (select from place_file f where f.name = m.name)$gone_too;"
  echo "select 'removing ' || name from place_gone order by name;"
  echo "select 'applying ' || name from place_due order by name;"
  # Before any insert, so a row one file gives to another is out of its way.
  delete_places "'place/' || place in (select name from place_due union all select name from place_gone)" $place_tables kill_objective soldier_event
  echo "delete from schema_migration where name in (select name from place_gone);"
  for name in ${asked[@]+"${asked[@]}"}; do
    echo "select exists (select from place_due where name = 'place/$name') as due \\gset"
    echo "\\if :due"
    echo "select set_config('content.place', '$name', true) as set_place \\gset"
    echo "\\i $places/$name.sql"
    echo "insert into schema_migration (name, sha256) select name, sha256 from place_due where name = 'place/$name' on conflict (name) do update set sha256 = excluded.sha256, applied_at = now();"
    echo "\\endif"
  done
}

# Whole before psql reads any of it: psql commits what it was given when its input ends early.
statements=$(places_statements) || exit 1
sql --single-transaction -f - <<<"$statements" || exit 1
