-- Every door rule of the dungeon events.
select event_id, creature_id, prop, used_creature_id
from content.dungeon_door
order by event_id, creature_id, prop;
