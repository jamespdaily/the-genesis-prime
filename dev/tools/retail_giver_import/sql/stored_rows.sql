-- The spawn rows the import reads to know who a world already stands and which maps a world
-- holds: every row that no run of the quest giver import wrote, of any source and unit type, with
-- its creature, world and place on the ground.
select
  creature_id,
  entity_type::int as entity_type,
  world_id,
  x,
  z
from spawn
where import_id is null
order by world_id, id;
