-- The doors, exit portals and teleport pads of Stormtalon's Lair (world 382) and the
-- Sanctuary of the Swordmaiden (world 1271). The entrances, Creature2 23700 and 52411, are
-- the world database's rows, as the Ruins of Kel Voreth's is, and are not here.
--
-- Every row: faction and display are its Creature2 row's: factionId and the first entry of
-- its display group; no outfit. Guess: it faces rotation 0, since a prop keeps its own.
-- Guess: its area is that of the nearest WorldLocation2 row of its world whose worldZoneId is
-- a WorldZone row.
--
-- Doors (`client`, unit type 4): each claims one prop by the prop's id, on the world's own
-- socket 0, at the prop's place (a 'PROp' record of the Map area files, or a prop of one of
-- their layouts; test/fixture/dungeon_props.tsv). Guess, every one: which creature stands at
-- which prop. The creature's description in the client and the prop's model suggest it, and no
-- row of the client ties the two:
--   35180 "Blade-Wind Door", 40735 and 36078 "Aethros Door", 36079 "Stormtalon Door"
--       the four stone walls of Stormtalon's Lair, one each
--   29894 "Sanctum Door"              the temple's south door, before Selene
--   39856 "Torine Route Door"         the twelve vine doors of the ring
--   44332 "Generic Boss Door"         the fourteen walls about the Swordmaiden's bosses
-- When each opens is the event's rule (genesis_prime/data/world/dungeon_event).
--
-- Exit portals (`client`, unit type 14): 40770 at WorldLocation2 51099 and 41148 at 51100.
-- Guess: that the exits stand there. The next rows of the run lie beside the exits retail
-- players saw in the Ruins of Kel Voreth and Skullcano, and 51099 beside the Lair's, but
-- the Sanctuary's was seen 48 units from 51100, and no row says what the places are for.
--
-- Teleport pads (`server_choice`, unit type 10): the client's "Teleportation Pad" creatures
-- 42801 (Strain Wing), 42803 (Pell Wing) and 42804 (Temple Wing), one at the end of each
-- wing. Guess: each stands where Jabbithole saw Spiritmother Selene's Echo there
-- (http://www.jabbithole.com/npcs/spiritmother-selenes-echo-85), y the client's floor, and
-- moves its user to WorldLocation2 22069 (genesis_prime/data/world/dungeon).
--
-- Gap: there is no pad back from the temple's side to a wing.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 4, 35180, 382, 271, -120.61, 5.82, 103.98, 0, 0, 0, 21780, 0, 219, 219, 23557895667907, 0, null, null, false),
  ('client', 4, 40735, 382, 271, -137.84, -21.11, 216.9, 0, 0, 0, 21780, 0, 219, 219, 23678154752195, 0, null, null, false),
  ('client', 4, 36078, 382, 271, 26.25, -40.86, 177.72, 0, 0, 0, 21780, 0, 219, 219, 23656679915715, 0, null, null, false),
  ('client', 4, 36079, 382, 271, 102.27, 0.54, 305.33, 0, 0, 0, 21780, 0, 219, 219, 23652384948419, 0, null, null, false),
  ('client', 4, 29894, 1271, 2260, 4239.73, -788, -3433.11, 0, 0, 0, 21526, 0, 219, 219, 1294653, 0, null, null, false),
  ('client', 4, 39856, 1271, 1348, 3835.77, -802.8, -3492.7, 0, 0, 0, 21780, 0, 219, 219, 2368434, 0, null, null, false),
  ('client', 4, 39856, 1271, 4802, 4065.85, -805.09, -3748.44, 0, 0, 0, 21780, 0, 219, 219, 2368444, 0, null, null, false),
  ('client', 4, 39856, 1271, 1348, 4441.93, -804.75, -3744.67, 0, 0, 0, 21780, 0, 219, 219, 2368456, 0, null, null, false),
  ('client', 4, 39856, 1271, 1556, 4682.79, -807.19, -3470.01, 0, 0, 0, 21780, 0, 219, 219, 2368457, 0, null, null, false),
  ('client', 4, 39856, 1271, 1554, 4399.96, -802.37, -2871.4, 0, 0, 0, 21780, 0, 219, 219, 2368468, 0, null, null, false),
  ('client', 4, 39856, 1271, 1554, 4047.39, -804.73, -2904.07, 0, 0, 0, 21780, 0, 219, 219, 2368469, 0, null, null, false),
  ('client', 4, 39856, 1271, 1555, 3845.47, -804.85, -3145.28, 0, 0, 0, 21780, 0, 219, 219, 2368471, 0, null, null, false),
  ('client', 4, 39856, 1271, 1556, 4689.4, -805.93, -3141.62, 0, 0, 0, 21780, 0, 219, 219, 2368644, 0, null, null, false),
  ('client', 4, 39856, 1271, 1553, 4250.12, -810.23, -3693.13, 0, 0, 0, 21780, 0, 219, 219, 2368637, 0, null, null, false),
  ('client', 4, 39856, 1271, 1555, 3905.13, -810.22, -3322.32, 0, 0, 0, 21780, 0, 219, 219, 2368641, 0, null, null, false),
  ('client', 4, 39856, 1271, 1554, 4250.29, -814.17, -2957.29, 0, 0, 0, 21780, 0, 219, 219, 2368642, 0, null, null, false),
  ('client', 4, 39856, 1271, 1556, 4622.38, -813.71, -3318.12, 0, 0, 0, 21780, 0, 219, 219, 2368645, 0, null, null, false),
  ('client', 4, 44332, 1271, 4805, 4092.38, -752.57, -2575.74, 0, 0, 0, 21780, 0, 219, 219, 2692636, 0, null, null, false),
  ('client', 4, 44332, 1271, 4805, 4058.67, -752.57, -2630.28, 0, 0, 0, 21780, 0, 219, 219, 2692637, 0, null, null, false),
  ('client', 4, 44332, 1271, 4805, 4091.57, -752.57, -2512.29, 0, 0, 0, 21780, 0, 219, 219, 2692640, 0, null, null, false),
  ('client', 4, 44332, 1271, 4802, 4258.37, -795.62, -3804.09, 0, 0, 0, 21780, 0, 219, 219, 2695905, 0, null, null, false),
  ('client', 4, 44332, 1271, 4802, 4200.7, -799.1, -3865.29, 0, 0, 0, 21780, 0, 219, 219, 2695909, 0, null, null, false),
  ('client', 4, 44332, 1271, 4802, 4313.04, -794.3, -3868.31, 0, 0, 0, 21780, 0, 219, 219, 2695910, 0, null, null, false),
  ('client', 4, 44332, 1271, 4804, 4995.89, -740.87, -3319.72, 0, 0, 0, 21780, 0, 219, 219, 2695961, 0, null, null, false),
  ('client', 4, 44332, 1271, 4804, 5013.78, -740.86, -3272.2, 0, 0, 0, 21780, 0, 219, 219, 2695968, 0, null, null, false),
  ('client', 4, 44332, 1271, 4804, 5012.31, -740.86, -3368.49, 0, 0, 0, 21780, 0, 219, 219, 2695975, 0, null, null, false),
  ('client', 4, 44332, 1271, 2180, 3516.1, -705.8, -3522.44, 0, 0, 0, 21780, 0, 219, 219, 2695987, 0, null, null, false),
  ('client', 4, 44332, 1271, 2180, 3514.91, -705.81, -3455.4, 0, 0, 0, 21780, 0, 219, 219, 2695989, 0, null, null, false),
  ('client', 4, 44332, 1271, 2180, 3557.75, -705.8, -3578.57, 0, 0, 0, 21780, 0, 219, 219, 2696034, 0, null, null, false),
  ('client', 4, 44332, 1271, 4804, 5070.1, -747.6, -3390.5, 0, 0, 0, 21780, 0, 219, 219, 7050329, 0, null, null, false),
  ('client', 4, 44332, 1271, 4804, 5072.57, -747.6, -3252.22, 0, 0, 0, 21780, 0, 219, 219, 7050330, 0, null, null, false),
  ('client', 14, 40770, 382, 271, 18.61, -8.92, 235.66, 0, 0, 0, 26914, 0, 219, 219, 0, 0, null, null, false),
  ('client', 14, 41148, 1271, 2260, 4240.71, -784.66, -3299.68, 0, 0, 0, 26914, 0, 219, 219, 0, 0, null, null, false),
  ('server_choice', 10, 42801, 1271, 2180, 3591, -727.43, -3545, 0, 0, 0, 27559, 0, 219, 219, 0, 0, null, null, false),
  ('server_choice', 10, 42803, 1271, 4805, 4033, -772.87, -2521, 0, 0, 0, 27559, 0, 219, 219, 0, 0, null, null, false),
  ('server_choice', 10, 42804, 1271, 4804, 5037, -757.96, -3282, 0, 0, 0, 27559, 0, 219, 219, 0, 0, null, null, false);
