-- The action sets a character has opened with unlock items, in number order, as the load hands
-- them to world entry (genesis_prime/character/ability/limited_action_set).
select action_set::int as action_set
from character_action_set_unlock
where character_id = $1
order by action_set;
