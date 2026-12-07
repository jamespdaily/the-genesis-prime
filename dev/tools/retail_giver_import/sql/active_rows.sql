-- The rows the import owns: every row a run of the quest giver import wrote that no run has
-- retired, with the values the import compares to tell a row it would write again from one it
-- would change. A row of another source, or of `retail_record` that no run wrote, is not returned.
select
  id,
  creature_id,
  entity_type,
  world_id,
  area_id,
  x,
  y,
  z,
  display_info_id,
  outfit_info_id,
  faction_id,
  base_faction_id,
  coalesce(page_url, '') as page_url,
  coalesce(captured, '') as captured,
  facing_guess,
  location_guess_of
from spawn
where import_id is not null and retired_by_import is null
order by creature_id, world_id, x, z;
