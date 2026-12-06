-- The tradeskills a character knows, in id order, as the load hands them to world entry.
select tradeskill_id, experience, active
from character_tradeskill
where character_id = $1
order by tradeskill_id;
