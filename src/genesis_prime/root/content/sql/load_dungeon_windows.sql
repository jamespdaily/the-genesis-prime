-- Every creature of a dungeon event that stands for a time only.
select event_id, creature_id, from_goal_id, until_goal_id
from content.dungeon_window
order by event_id, creature_id;
