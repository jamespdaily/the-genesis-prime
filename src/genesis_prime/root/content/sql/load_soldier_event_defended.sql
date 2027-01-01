select event_id, creature_id, level, world_id, world_zone_id, x, y, z, health_share
from content.soldier_event_defended
order by event_id, position
