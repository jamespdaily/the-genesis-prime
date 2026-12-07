-- Writes the rows the import wants (`$1` is the run that writes them, `$2` their source,
-- `$3` to the last parameter their columns) that the table has no unretired row of that
-- source for, as rows of that source with no source row. A row of another source with the
-- same creature and spell, or the same place in the creature's list, is refused by the
-- table's own keys.
insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, source, import_id)
select creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, $2, $1
from unnest($3::int[], $4::int[], $5::smallint[], $6::int[], $7::text[])
  as incoming (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source)
where not exists (
  select 1
  from creature_special as existing
  where existing.creature_id = incoming.creature_id
    and existing.spell4_id = incoming.spell4_id
    and existing.source = $2
    and existing.retired_by_import is null
);
