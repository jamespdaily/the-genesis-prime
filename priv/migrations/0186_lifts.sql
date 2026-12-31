-- Grimvault's 20 lifts: platforms (entity type 11, Creature2 43196 "Eldan Elevator") on the client's own paths
-- (Spline2) where no stored spawn stands. Each stands at its path's first node, turned the way that node faces,
-- and walks the path back and forth (mode 6) at the path's own timing (speed -1). That a lift runs by itself,
-- without a rider, is the server's guess.
--
-- - `bezgelor_guess`: the 16 lifts to the ledges of the generators, 12025 to 12032 in the Exile's hall and 11570,
--   11573 to 11575 and 11577 to 11580 in the Dominion's (zone 2127). bezgelor marks its own as a guess.
-- - `server_choice`: the 4 lifts of Core Floor 2, 12929, 12930, 16203 and 16204. Their zone, 2275, is that of the
--   client's two pad markers of the floor, one on each side of the lifts (WorldLocation2 33446 and 33447).
--
-- Display 25552 and faction 219 are those of the world database's stored Eldan Elevators of this world.

with lift (spline_id, source, area_id, x, y, z, yaw) as (
  values
  (11570, 'bezgelor_guess', 2127, 2667.894, -946.840, -1314.098, -0.4029),
  (11573, 'bezgelor_guess', 2127, 2798.498, -946.840, -1183.444, -1.1739),
  (11574, 'bezgelor_guess', 2127, 2798.212, -946.840, -998.634, -1.9455),
  (11575, 'bezgelor_guess', 2127, 2667.830, -946.840, -868.205, -2.7337),
  (11577, 'bezgelor_guess', 2127, 2483.195, -946.840, -868.231, 2.7581),
  (11578, 'bezgelor_guess', 2127, 2352.969, -946.840, -998.918, 1.9674),
  (11579, 'bezgelor_guess', 2127, 2352.759, -946.840, -1183.500, 1.1805),
  (11580, 'bezgelor_guess', 2127, 2483.245, -946.840, -1313.998, 0.3888),
  (12025, 'bezgelor_guess', 2127, 1568.092, -936.760, -1368.000, -1.0865),
  (12026, 'bezgelor_guess', 2127, 1584.631, -936.760, -1184.887, -1.8728),
  (12027, 'bezgelor_guess', 2127, 1466.020, -936.760, -1044.148, -2.6546),
  (12028, 'bezgelor_guess', 2127, 1282.754, -936.760, -1028.470, 2.8335),
  (12029, 'bezgelor_guess', 2127, 1141.828, -936.760, -1146.216, 2.0570),
  (12030, 'bezgelor_guess', 2127, 1126.202, -936.760, -1329.553, 1.2687),
  (12031, 'bezgelor_guess', 2127, 1244.450, -936.760, -1470.031, 0.4855),
  (12032, 'bezgelor_guess', 2127, 1427.212, -936.760, -1486.127, -0.3173),
  (12929, 'server_choice', 2275, 423.159, -1078.613, -5296.087, 0.0),
  (12930, 'server_choice', 2275, 437.188, -1078.659, -5296.064, 0.0),
  (16203, 'server_choice', 2275, 423.159, -1078.686, -5399.094, 0.0),
  (16204, 'server_choice', 2275, 437.188, -1078.693, -5399.071, 0.0)
),
stood as (
  insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
  select source, 11, 43196, 1061, area_id, x, y, z, yaw, 0, 0, 25552, 0, 219, 219, 0, 0, null, null, false
  from lift
  order by spline_id
  returning id, x, z
)
-- Each of the 20 stands at its own x and z, which the insert keeps as they were given.
insert into content.spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z)
select stood.id, lift.spline_id, 6, -1, 0, 0, 0
from stood
join lift on stood.x = lift.x::real and stood.z = lift.z::real;
