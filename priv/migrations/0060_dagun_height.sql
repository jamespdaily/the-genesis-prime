-- The 27 Virtual Defense Daguns of migration 0008 (Creature2 73465, World 3460) keep the height
-- of the retail beast each was offset from, which is another place's: 13 of them stood more than 2
-- below the ground at their own place, and the client lifts a unit at most 2. Each now stands at
-- the ground read at its place (the server's ground read of the world's terrain files, in three
-- decimals), as every creature the server places itself does. A row is found by its place, which
-- no other server-choice row of the world shares.
update spawn
set y = ground.y
from (values
  (22.259363, 314.63672, -873.850),
  (55.045074, 321.35345, -872.545),
  (68.88883, 308.35855, -873.629),
  (-4.867986, 318.61136, -870.983),
  (-2.9100862, 269.8455, -870.995),
  (62.041134, 266.71915, -874.578),
  (9.354534, 304.77795, -873.041),
  (55.472225, 323.81924, -872.440),
  (67.33862, 308.88153, -873.825),
  (68.00666, 282.8051, -873.063),
  (81.96808, 287.14032, -870.360),
  (28.645695, 252.05501, -876.727),
  (6.467694, 328.73, -874.068),
  (21.113693, 315.014, -873.876),
  (57.112694, 320.971, -873.216),
  (7.992694, 307.932, -872.476),
  (33.606693, 296.256, -874.445),
  (-3.7333062, 317.565, -870.918),
  (-8.992306, 287.069, -872.098),
  (37.104694, 310.53302, -874.487),
  (10.922694, 264.74103, -873.616),
  (43.136692, 325.143, -871.714),
  (3.8706937, 280.48502, -873.293),
  (38.115692, 312.1384, -874.305),
  (-3.335606, 319.7764, -871.075),
  (32.797356, 292.81204, -874.389),
  (84.831436, 290.5744, -870.343)
) as ground (x, z, y)
where spawn.source = 'server_choice'
  and spawn.creature_id = 73465
  and spawn.world_id = 3460
  and spawn.x = ground.x::real
  and spawn.z = ground.z::real;
