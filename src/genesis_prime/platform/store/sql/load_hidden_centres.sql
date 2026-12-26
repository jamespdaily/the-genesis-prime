-- Where the hidden circles of the character `$1` lie, those it has tried for, in id order.
select tradeskill_schematic2_id, centre_x, centre_y
from character_hidden_centre
where character_id = $1
order by tradeskill_schematic2_id;
