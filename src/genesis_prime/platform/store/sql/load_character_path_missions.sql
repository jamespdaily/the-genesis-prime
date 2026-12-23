-- The path mission progress a character holds, in mission id order, as the load hands it to
-- world entry.
select path_mission_id, completed, objective_word, state_word
from character_path_mission
where character_id = $1
order by path_mission_id;
