-- The grid or circuit craft the character `$1` has started and not yet finished or abandoned: one row or
-- none.
select craft_id, tradeskill_schematic2_id, craft_count, additive_count, marker_x, marker_y,
  socket_groups
from character_current_craft
where character_id = $1;
