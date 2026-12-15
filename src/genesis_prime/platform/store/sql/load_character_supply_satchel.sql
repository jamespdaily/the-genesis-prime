-- The counts a character's supply satchel holds, in material id order, as the load hands them
-- to world entry: the material and its count.
select material_id, count
from character_supply_satchel
where character_id = $1
order by material_id;
