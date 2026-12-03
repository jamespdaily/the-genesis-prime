-- Retires the retail-record lists named by id (`$1` is the run that retires them, `$2` the
-- ids). A list of another source is never retired, whatever the ids say.
update creature_drop_list
set retired_by_import = $1
where id = any($2::bigint[])
  and source = 'retail_record'
  and retired_by_import is null;
