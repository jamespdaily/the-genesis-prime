-- Retires the rows of one source of `creature_special` that no run has retired and that
-- are not one of the rows the import would write for it, whole (`$1` is the run that
-- retires them, `$2` the source; `$3` to the last parameter are the columns of the rows to
-- write). Rows of any other source are left alone.
update creature_special
set retired_by_import = $1
where source = $2
  and retired_by_import is null
  and not exists (
    select 1
    from unnest($3::int[], $4::int[], $5::smallint[], $6::int[], $7::text[])
      as incoming (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source)
    where incoming.creature_id = creature_special.creature_id
      and incoming.spell4_id = creature_special.spell4_id
      and incoming.order_index = creature_special.order_index
      and incoming.cooldown_ms = creature_special.cooldown_ms
      and incoming.cooldown_source = creature_special.cooldown_source
  );
