-- The talents a character has picked, by tradeskill and tier, as the load hands them to world
-- entry.
select tradeskill_id, tier_index, bonus_id
from character_tradeskill_talent
where character_id = $1
order by tradeskill_id, tier_index;
