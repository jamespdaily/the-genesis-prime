-- Every goal a door waits for.
select event_id, creature_id, prop, objective_id
from content.dungeon_door_goal
order by event_id, creature_id, prop, objective_id;
