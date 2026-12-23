-- The doors of the Ruins of Kel Voreth (world 1336) that its event opens or leaves open.
--
-- Every row is a door (unit type 4) that claims one prop of the client's area files by the
-- prop's id, on the world's own socket 0, at the prop's place (`client`: the 'PROp' record
-- of the Map/OsunDungeon area files). Faction, display and outfit are its Creature2 row's:
-- factionId, the one entry of its display group, and no outfit. Guess: it faces rotation 0,
-- since the prop keeps its own. Guess: its area is that of the nearest WorldLocation2 row
-- of world 1336 whose worldZoneId is a WorldZone row.
--
-- Which creature stands at which prop is another server's (bezgelor), not the client's:
--   32778 "e444 - Grond's Gate"              1376282  PRP_Door_Osun_A_000
--   32779 "e444 - To Act 2 Gate"             1382663  PRP_Door_Osun_A_000
--   54221 "e446 - Post Drokk Forcefield"     4709293  PRP_Door_Generic_Forcefield_001
--   34155 "e446 - Drokk - Door"              the eight PRP_Walls_Generic_BossIndicator_Hexagon_001
--                                            around Drokk (2697132, 35, 36, 41, 42) and Trogun (2697115, 19, 23)
-- Guess: the second gate is 1382663. A third prop of its model, 1376281, has no creature.
--
-- Gap: Creature2 32777 "e444 - Blood Pit Gate" has no prop known, so it is not placed.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id)
values
  ('client', 4, 32778, 1336, 1662, 255.63, -925.33, 164.52, 0, 0, 0, 21526, 0, 219, 219, 1376282, 0),
  ('client', 4, 32779, 1336, 1662, 268.81, -915.3, 296.38, 0, 0, 0, 21526, 0, 219, 219, 1382663, 0),
  ('client', 4, 54221, 1336, 1660, 474.48, -905.59, 836.79, 0, 0, 0, 21526, 0, 219, 219, 4709293, 0),
  ('client', 4, 34155, 1336, 4789, 594.9, -869.26, 880.7, 0, 0, 0, 21526, 0, 219, 219, 2697132, 0),
  ('client', 4, 34155, 1336, 4789, 648.54, -871.4, 947.48, 0, 0, 0, 21526, 0, 219, 219, 2697135, 0),
  ('client', 4, 34155, 1336, 4789, 643.3, -869.37, 899.96, 0, 0, 0, 21526, 0, 219, 219, 2697136, 0),
  ('client', 4, 34155, 1336, 4789, 543.79, -869.96, 944.34, 0, 0, 0, 21526, 0, 219, 219, 2697141, 0),
  ('client', 4, 34155, 1336, 4789, 548.35, -868.42, 899.54, 0, 0, 0, 21526, 0, 219, 219, 2697142, 0),
  ('client', 4, 34155, 1336, 4790, 37.76, -720.64, 931.9, 0, 0, 0, 21526, 0, 219, 219, 2697115, 0),
  ('client', 4, 34155, 1336, 4790, -21.71, -721.72, 909.11, 0, 0, 0, 21526, 0, 219, 219, 2697119, 0),
  ('client', 4, 34155, 1336, 4790, 61.85, -721.53, 989.87, 0, 0, 0, 21526, 0, 219, 219, 2697123, 0);
