-- The stored stands a zone's rows are compared with, in every world: all but those
-- a run of the retail stands import wrote (`import_id`) and those of the place
-- being written ($1, its file's name; the empty string names no place).
select source, creature_id, world_id, area_id, x, y, z
from spawn
where import_id is null and (place = '' or place <> $1)
order by id;
