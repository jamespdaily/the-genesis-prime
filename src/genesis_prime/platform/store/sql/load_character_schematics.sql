-- The recipes a character has learned, in id order, as the load hands them to world entry.
select tradeskill_schematic2_id
from character_schematic
where character_id = $1
order by tradeskill_schematic2_id;
