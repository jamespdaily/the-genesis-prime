-- Makes whole each item of the lists `$2` and `$3` at the same position (its guid and the
-- points it has lost as the asker's connection holds it), for a repair a guild pays. Only an
-- item of the character `$1`, worn (location 0) or in its bags (location 1), whose row has lost
-- no more than that: a death's wear reaches the row with a later place save, so the row may be
-- behind, and a row that has lost more was worn after the ask was made. It returns a row for
-- each item it made whole, so fewer rows than items says one is not as named.
with repaired as (
  select change.item_guid, change.lost
  from unnest($2::bigint[], $3::int[])
    as change (item_guid, lost)
)
update character_item as held
set durability_lost = 0
from repaired
where held.item_guid = repaired.item_guid
  and held.character_id = $1
  and held.location in (0, 1)
  and held.durability_lost <= repaired.lost
returning held.item_guid;
