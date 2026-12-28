-- Every part of the walks, in the order of its walk.
select event_id, creature_id, position, spline_id, location_id, pause_ms
from content.dungeon_walk_part
order by event_id, creature_id, position;
