-- Every goal of the dungeon events, by event and then in the order of its step or of the bonus
-- goals.
select
  objective_id, event_id, step, position, kind, creature_ids, creature_weights, location_id,
  landing_location_id, area_zone_id, area_x, area_z, area_radius, spent, held, walker_id,
  walk_mark, opens_with_id, opens_after_id, spell_ids, opens_near_radius,
  opens_near_location_id, opens_near_x, opens_near_z
from content.dungeon_goal
order by event_id, step, position;
