-- The doors of the expedition Infestation (world 1232), all Creature2 22494, "Expedition Door"
-- (`client`, unit type 4): each claims one prop by the prop's id, on the world's own socket 0,
-- at the prop's place (test/fixture/dungeon_props.tsv). Faction is its Creature2 row's
-- factionId and display the first entry of its display group. Guess: its area is that of the
-- nearest WorldLocation2 row of its world whose worldZoneId is a WorldZone row.
--
-- Guess: which three of the props of that model are its doors. The airlock (prop 1070889), the
-- door to the hallway (2209465) and the door to the Medical Bay (1070904) bar the way; the
-- model's other props stand beside it and get no creature. What opens each is the event's rule
-- (genesis_prime/data/world/dungeon_event).
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 4, 22494, 1232, 2264, 0.01, -497.2, 100.75, 0, 0, 0, 24764, 0, 219, 219, 1070889, 0, null, null, false),
  ('client', 4, 22494, 1232, 2263, -72.39, -512.68, 139.18, 0, 0, 0, 24764, 0, 219, 219, 2209465, 0, null, null, false),
  ('client', 4, 22494, 1232, 1172, -34.13, -522.84, 86.57, 0, 0, 0, 24764, 0, 219, 219, 1070904, 0, null, null, false);
