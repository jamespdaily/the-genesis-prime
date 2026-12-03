-- Writes the rows of the lists the run `$1` wrote (`$2` to `$4` are the columns of the
-- rows: the creature, the item and its drops), each with its list's kills and source.
insert into creature_drop (list_id, kills, source, item2_id, drops)
select l.id, l.kills, l.source, incoming.item2_id, incoming.drops
from unnest($2::int[], $3::int[], $4::int[]) as incoming (creature_id, item2_id, drops)
join creature_drop_list as l
  on l.creature_id = incoming.creature_id
  and l.import_id = $1
  and l.retired_by_import is null;
