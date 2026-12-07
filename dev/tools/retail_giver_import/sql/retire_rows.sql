-- Retires the rows of the import named by id (`$1` is the run that retires them, `$2` the ids).
-- A row no run wrote is never retired, whatever the ids say.
update spawn
set retired_by_import = $1
where id = any($2::int[])
  and import_id is not null
  and retired_by_import is null;
