-- Every row of the cave_entrance table with the places of its two pads, in event order: the
-- one query the load makes of the table at start (genesis_prime/root/content/cave_entrance).
-- The checks run on these rows, not in SQL.
select
  cave_entrance.public_event_id,
  cave_entrance.arrival_world_location2_id,
  surface.id as surface_spawn_id,
  surface.world_id as surface_world_id,
  surface.area_id as surface_zone_id,
  surface.x as surface_x,
  surface.y as surface_y,
  surface.z as surface_z,
  cave.id as cave_spawn_id,
  cave.world_id as cave_world_id
from cave_entrance
join spawn as surface on surface.id = cave_entrance.surface_spawn_id
join spawn as cave on cave.id = cave_entrance.cave_spawn_id
order by cave_entrance.public_event_id;
