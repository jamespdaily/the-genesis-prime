-- The PathReward rows whose items a character has been given, in id order, as the load hands
-- them to world entry.
select path_reward_id
from character_path_reward
where character_id = $1
order by path_reward_id;
