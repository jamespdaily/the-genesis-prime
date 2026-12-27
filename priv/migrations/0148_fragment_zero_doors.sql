-- The doors of the expedition Fragment Zero (world 3180), all Creature2 65769, "Iris Door"
-- (`client`, unit type 4): two for each of its three airlocks, each claiming one prop by the
-- prop's id, on the world's own socket 0, at the prop's place (test/fixture/dungeon_props.tsv).
-- Faction is its Creature2 row's factionId and display the first entry of its display group.
-- Guess: its area is that of the nearest WorldLocation2 row of its world whose worldZoneId is a
-- WorldZone row.
--
-- Guess: that Creature2 65769 is what claims these props (another server's reading). What opens
-- each is the event's rule (genesis_prime/data/world/dungeon_event).
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 4, 65769, 3180, 4625, 9696.38, -769.33, -6097, 0, 0, 0, 24060, 0, 219, 219, 16071773869041, 0, null, null, false),
  ('client', 4, 65769, 3180, 4625, 9665.15, -769.33, -6100.08, 0, 0, 0, 24060, 0, 219, 219, 16316587004913, 0, null, null, false),
  ('client', 4, 65769, 3180, 4620, 10102.53, -773.93, -6117.73, 0, 0, 0, 24060, 0, 219, 219, 52694960002010, 0, null, null, false),
  ('client', 4, 65769, 3180, 4630, 10132.88, -781.86, -6117.77, 0, 0, 0, 24060, 0, 219, 219, 52798039217114, 0, null, null, false),
  ('client', 4, 65769, 3180, 4633, 9834.37, -782.47, -6300.95, 0, 0, 0, 24060, 0, 219, 219, 46372768142324, 0, null, null, false),
  ('client', 4, 65769, 3180, 4633, 9827.51, -782.47, -6331.56, 0, 0, 0, 24060, 0, 219, 219, 46269688927220, 0, null, null, false);
