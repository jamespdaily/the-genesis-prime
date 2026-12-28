-- Every dungeon, in world order.
select
  world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius,
  fall_height, finder_map_id
from content.dungeon
order by world_id;
