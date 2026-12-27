-- The creatures, objects and exit portal of the expedition Infestation (world 1232), which has
-- none before these rows. Its shuttles, Creature2 22988 and 36831, are the world database's
-- rows, as Skullcano's boat is, and are not here.
--
-- Every row: faction is its Creature2 row's factionId, display the first entry of its display
-- group; no outfit. Guess: it faces rotation 0 (a prop keeps its own). Guess: its area is that
-- of the nearest WorldLocation2 row of its world whose worldZoneId is a WorldZone row.
--
-- Guess, every `client` row: what its WorldLocation2 row or prop is for. No row of the client
-- says it; the retail sightings of Jabbithole's map "Expedition: Salvage Rights", named below,
-- are its source.
--   26833 the Cyclopean Parasite, the boss: WorldLocation2 49446
--         (http://www.jabbithole.com/npcs/cyclopean-parasite-25)
--   22662 the control panel: WorldLocation2 16461
--         (http://www.jabbithole.com/npcs/control-panel-25)
--   22493 the three vents, each claiming a vent prop (test/fixture/dungeon_props.tsv) and at its
--         place, which lies by WorldLocation2 33178, 33177 and 33179
--         (http://www.jabbithole.com/npcs/vent-25)
--   36844 six hull breaches: WorldLocation2 32904, 32905, 32906, 32908, 32909 and 32912, of
--         the nine places seen; which six is this project's choice
--         (http://www.jabbithole.com/npcs/hull-breach-25)
--   22489 the medical supplies: WorldLocation2 16349
--         (http://www.jabbithole.com/npcs/medical-supplies-25)
--   22806 the exit portal: WorldLocation2 33170
--         (http://www.jabbithole.com/npcs/return-to-nexus-25)
--
-- Lumbering Parasites (`retail_record`): six of the places of Creature2 22669 seen, y the
-- client's floor. Guess: which six, and that they are those of the goal's count.
--
-- Ordinary creatures (`retail_record` with its page): Jabbithole's sightings of the Scuttling
-- Shredder, the Lashing Horror and the Lashing Terror outside the Veteran version, 282 of them.
-- The sighting with the most others within 10 takes them as one place, the first read of equal
-- ones, again until none is left. A place with 5 sightings or more has one creature, of the
-- name seen most there, at the sighting of that name's most seen page nearest the place's
-- middle: 12 places. y is the client's floor there that a walk from the start comes near (a
-- grid of 2 m that climbs floors and passes through walls), of several the one nearest in
-- height to the nearest place with one floor. Guess: the radius 10, which the small rooms
-- ask for, the least count 5 and that choice of floor.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 26833, 1232, 1158, -0.33, -499.99, 35.1, 0, 0, 0, 27929, 0, 845, 845, 0, 0, null, null, false),
  ('retail_record', 0, 22669, 1232, 1158, 0, -499.99, 84, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 22669, 1232, 2262, -124, -510.2, 114, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 22669, 1232, 2263, -67, -497.26, 139, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 22669, 1232, 2264, 1, -497.19, 114, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 22669, 1232, 2262, -71, -497.2, 117, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 22669, 1232, 1172, -33, -522.62, 60, 0, 0, 0, 23036, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/lumbering-parasite-25', '20160410145034', true),
  ('retail_record', 0, 36505, 1232, 2262, -71, -497.2, 115, 0, 0, 0, 24917, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/scuttling-shredder-25', '20170902163138', true),
  ('retail_record', 0, 36505, 1232, 2262, -57, -497.28, 137, 0, 0, 0, 24917, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/scuttling-shredder-25', '20170902163138', true),
  ('retail_record', 0, 36505, 1232, 1158, -3, -499.97, 34, 0, 0, 0, 24917, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/scuttling-shredder-25', '20170902163138', true),
  ('retail_record', 0, 36505, 1232, 2264, 2, -497.18, 113, 0, 0, 0, 24917, 0, 218, 218, 0, 0, 'http://www.jabbithole.com/npcs/scuttling-shredder-25', '20170902163138', true),
  ('retail_record', 0, 36506, 1232, 2262, -127, -510.28, 117, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 36506, 1232, 2262, -118, -510.26, 142, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 36506, 1232, 2262, -91, -512.97, 143, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 36506, 1232, 1158, -9, -500, 76, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 36506, 1232, 1158, 0, -499.79, 51, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 36506, 1232, 1158, 4, -500.02, 68, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-horror-25', '20181217233435', true),
  ('retail_record', 0, 53820, 1232, 2264, -18, -497.29, 137, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-terror-25', '20181217233003', true),
  ('retail_record', 0, 53820, 1232, 2264, -7, -497.32, 128, 0, 0, 0, 21629, 0, 218, 218, 0, 0, 'http://www.jabbithole.com:80/npcs/lashing-terror-25', '20181217233003', true),
  ('client', 0, 22662, 1232, 2263, -28.25, -521, 88.99, 0, 0, 0, 23952, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 22493, 1232, 1158, -5.15, -500, 30.84, 0, 0, 0, 24987, 0, 219, 219, 1070943, 0, null, null, false),
  ('client', 10, 22493, 1232, 1158, 11.23, -500, 67.82, 0, 0, 0, 24987, 0, 219, 219, 1070942, 0, null, null, false),
  ('client', 10, 22493, 1232, 1158, -10.99, -500, 78.82, 0, 0, 0, 24987, 0, 219, 219, 1070941, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -101.74, -502.17, 171.67, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -141.33, -510.34, 117.81, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -132.39, -503.31, 185.57, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -132.66, -505.35, 90.78, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -123.62, -510.2, 103.27, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 36844, 1232, 2262, -82.97, -509.08, 160.11, 0, 0, 0, 27413, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 22489, 1232, 1172, -78.59, -525.6, 51.98, 0, 0, 0, 24510, 0, 219, 219, 0, 0, null, null, false),
  ('client', 14, 22806, 1232, 1158, 5.46, -500, -12.14, 0, 0, 0, 23952, 0, 219, 219, 0, 0, null, null, false);
