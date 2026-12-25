-- Every item the nodes of a tradeskill tier give, in tier and item order.
select tradeskill_tier_id, item2_id, role, drops, "of" as of_count
from content.harvest_yield
order by tradeskill_tier_id, item2_id;
