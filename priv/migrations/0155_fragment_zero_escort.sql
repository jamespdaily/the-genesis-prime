-- Where the walkers of Fragment Zero (world 3180) start, the Captain Hugo of the way back and
-- the Skeech that lie in wait for him.
--
-- A walker is stored at its spline's second node, where it is travelled from: Captain Hugo of
-- his cell (68886) at spline 21838's, the friendly Skeech (67991) at spline 21412's. Captain
-- Hugo of the ship (68854) is stored where spline 21920 ends. Captain Hugo of the way back
-- (68860) is stored at WorldLocation2 49299, the airlock, straight before spline 21842.
--
-- The six that lie in wait (`client` for the nodes): Creature2 69062 twice, 69063 twice, 69064
-- and 69065 once, 3 to each side of spline 21842's nodes of eventId 1, 2 and 3. Guess: which
-- stands at which node, and how far apart.
--
-- Every row: faction is its Creature2 row's factionId, display the entry of its display group.
-- Guess: it faces rotation 0. Its area is that of the nearest WorldLocation2 row of its world
-- whose worldZoneId is a WorldZone row (a guess). y is the floor of the client's files that a
-- walk from the arrival place WorldLocation2 48725 reaches (scripts/data/stored_floors.py,
-- test/fixture/stored_floors.tsv).
update spawn set x = 9597.45, y = -817.05, z = -6524.18, area_id = 4635
  where world_id = 3180 and creature_id = 68886;
update spawn set x = 9848.11, y = -765.96, z = -5838.61
  where world_id = 3180 and creature_id = 68854;
update spawn set x = 9870.65, y = -766.31, z = -5923.59, area_id = 4619
  where world_id = 3180 and creature_id = 67991;

insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 68860, 3180, 4620, 9853.2, -779.35, -6263.22, 0, 0, 0, 28898, 0, 466, 466, 0, 0, null, null, false),
  ('client', 0, 69062, 3180, 4620, 9867.88, -783.33, -6157.84, 0, 0, 0, 36883, 0, 248, 248, 0, 0, null, null, false),
  ('client', 0, 69062, 3180, 4620, 9873.88, -783.58, -6157.84, 0, 0, 0, 36883, 0, 248, 248, 0, 0, null, null, false),
  ('client', 0, 69063, 3180, 4620, 9882.7, -782.92, -6071.31, 0, 0, 0, 36884, 0, 248, 248, 0, 0, null, null, false),
  ('client', 0, 69063, 3180, 4620, 9888.7, -782.91, -6071.31, 0, 0, 0, 36884, 0, 248, 248, 0, 0, null, null, false),
  ('client', 0, 69064, 3180, 4620, 9876.26, -778.51, -5987.69, 0, 0, 0, 36885, 0, 248, 248, 0, 0, null, null, false),
  ('client', 0, 69065, 3180, 4620, 9882.26, -778.94, -5987.69, 0, 0, 0, 36892, 0, 248, 248, 0, 0, null, null, false);
