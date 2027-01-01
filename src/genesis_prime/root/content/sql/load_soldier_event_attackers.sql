select event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss
from content.soldier_event_attacker
order by event_id, wave_index, x, z
