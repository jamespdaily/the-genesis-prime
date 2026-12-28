-- Every teleport pad and lift.
select creature_id, world_id, landing_location_id, after_goal_id
from content.dungeon_pad
order by world_id, creature_id;
