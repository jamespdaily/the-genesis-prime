-- The quest goals the moments of the dungeons' events do.
select quest2_id, objective_id, event_id, opens_goal_id
from content.dungeon_quest_goal
order by quest2_id, objective_id;
