-- Every walk of the dungeon events.
select event_id, creature_id, opens_goal_id, with_group
from content.dungeon_walk
order by event_id, creature_id;
