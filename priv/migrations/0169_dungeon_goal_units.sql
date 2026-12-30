-- The units of the optional goals of the four open dungeons that a use or a death finishes and
-- that no stored unit finished, the 18 goals and the limits of the medals.
--
-- Places (`source`):
--   - The treasures (Creature2 24675) and missile panels (25230) of Skullcano stand at the
--     client's WorldLocation2 rows 50956 to 50960 and 50953 to 50955, which its
--     QuestDirection rows 2436 and 2437 name (`client`).
--   - The Sanctuary's Demon (29254) and Ravager (29198) stand at the WorldLocation2 rows that
--     the rows of their goals 504 and 639 name, 23256 and 23254, each of radius 1 (`client`).
--   - Its Guardian (28774) stands at the row its goal 629 names, 22136, but that is the middle
--     of an area of radius 160 which other goals share, and players saw the Guardian 4 to 187
--     away from it: that it stands there is another server's guess (`bezgelor_guess`), as are
--     two of the eight Totems of Flame. Players saw no place for those two totems; they are the
--     two of that server's eight farthest from the six sightings.
--   - Every other unit stands where players saw it, its page and the day of the sighting on
--     its row (`retail_record`).
--
-- A sighting says x and z only, so each height is a floor of the client's files that a walk
-- over its triangles gets within a click of, at the level of the units around it where one
-- does. Six places with no floor at the sighting stand within 0.5 of it. A unit at a client row
-- stands on the floor nearest the row's own height. The walk starts at Kel Voreth's stored
-- creatures, since its way in is shut to it, and also spreads outside the dungeon, so a floor
-- far from the height of the units around it proves no way there. Two of the 12 Data Storages,
-- at (463, 859) and (490, 940), are such, and their goal needs 6.
--
-- Left out: the two Data Storages seen at (721, 667) and (721, 668) in Gurka's room, where no
-- walk of the room gets within a click of a floor and the next one is 26 above it; a Tainted Stem at (218, 221), 2.8 from walked
-- ground, where 31 others stand and 15 are needed; War Supplies at (156, 666) and (219, 776);
-- four sightings of a Foe Sack near (0, 0), off the played area. Of two sightings 1 apart, which
-- may be one object, both stand.
--
-- How many stand is a guess. Where players saw more objects than a goal needs, all that are
-- not left out stand, as do the 21 lava nodes they saw. 26 Slaves and 20 Pell stand beside
-- the stored ones, spread over the sightings, and 8 Spirits, so a group that misses one can
-- still finish the goal. That all of them stand at once is a guess too: a sighting holds no
-- time.
insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('retail_record', 32, 17191, 382, 271, -230, -31.87, 130, 0, 0, 0, 21397, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-cage-19', '20170915071933', true),
  ('retail_record', 32, 17191, 382, 271, -226, -30.69, 86, 0, 0, 0, 21397, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-cage-19', '20170915071933', true),
  ('retail_record', 32, 17191, 382, 271, -203, -32.52, 194, 0, 0, 0, 21397, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-cage-19', '20170915071933', true),
  ('retail_record', 32, 17191, 382, 271, -180, -32.3, 105, 0, 0, 0, 21397, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-cage-19', '20170915071933', true),
  ('retail_record', 32, 17191, 382, 271, -149, -32.7, 177, 0, 0, 0, 21397, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-cage-19', '20170915071933', true),
  ('retail_record', 10, 24307, 382, 271, -141, -32.86, 239, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -140, -33.2, 196, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -139, -35.4, 234, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -136, -36.07, 234, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -130, -32.34, 183, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -128, -33.79, 183, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -120.5, -6.74, 156, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -120, -7.71, 159, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -119, -7.89, 139, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -117, -8.96, 137, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -116, -8.08, 162, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -58, -39.85, 261, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -52, -43.59, 254, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -43, 14.01, 20, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -40, 13.7, 17, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -26, -44.94, 246, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -24, -45.35, 243, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, -15, -47.3, 235, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 24, 9.91, 48, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 27, 0.3, 151, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 29, 0.3, 150, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 35, 0.28, 149, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 39, 16.42, 49, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 39, 12.62, 89, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 41, 12.68, 89, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 43.5, 0.69, 135, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 49, 0.9, 131, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 76, -45.87, 161, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 84, -45.22, 159, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 85, -45.03, 155, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24307, 382, 271, 212, -31.41, 218, 0, 0, 0, 36934, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/tainted-flower-stem-19', '20170915071217', true),
  ('retail_record', 10, 24314, 382, 271, -95, -9.07, 158, 0, 0, 0, 22896, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/thundercall-data-altar-19', '20170915073455', true),
  ('retail_record', 0, 34697, 382, 271, -209, -32.01, 162, 0, 0, 0, 22432, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-shaman-19', '20181025192602', true),
  ('retail_record', 0, 34697, 382, 271, 135, -40.13, 191, 0, 0, 0, 22432, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-shaman-19', '20181025192602', true),
  ('retail_record', 0, 34697, 382, 271, 144, -35.44, 210, 0, 0, 0, 22432, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-shaman-19', '20181025192602', true),
  ('retail_record', 0, 34697, 382, 271, 156, -31.87, 236, 0, 0, 0, 22432, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-shaman-19', '20181025192602', true),
  ('retail_record', 0, 34697, 382, 271, 161, -22.47, 316, 0, 0, 0, 22432, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-shaman-19', '20181025192602', true),
  ('retail_record', 0, 36758, 382, 271, -10, -1.29, 125, 0, 0, 0, 22437, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-sentinel-19', '20181225201028', true),
  ('retail_record', 0, 36758, 382, 271, 2, -0.46, 130, 0, 0, 0, 22437, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-sentinel-19', '20181225201028', true),
  ('retail_record', 0, 36758, 382, 271, 16, 8.31, 99, 0, 0, 0, 22437, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-sentinel-19', '20181225201028', true),
  ('retail_record', 0, 36758, 382, 271, 158, -37.02, 183, 0, 0, 0, 22437, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-sentinel-19', '20181225201028', true),
  ('retail_record', 0, 36758, 382, 271, 161, -29.84, 247, 0, 0, 0, 22437, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-sentinel-19', '20181225201028', true),
  ('retail_record', 0, 36796, 382, 271, -216, -31.14, 141, 0, 0, 0, 27141, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-weaver-19', '20181228011743', true),
  ('retail_record', 0, 36796, 382, 271, -155, -32.52, 158, 0, 0, 0, 27141, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-weaver-19', '20181228011743', true),
  ('retail_record', 0, 36796, 382, 271, -34, -5.62, 148, 0, 0, 0, 27141, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-weaver-19', '20181228011743', true),
  ('retail_record', 0, 36796, 382, 271, 173, -28.4, 268, 0, 0, 0, 27141, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-weaver-19', '20181228011743', true),
  ('retail_record', 0, 36796, 382, 271, 176, -31.85, 230, 0, 0, 0, 27141, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-weaver-19', '20181228011743', true),
  ('retail_record', 0, 36862, 382, 271, -38, -6.73, 128, 0, 0, 0, 27139, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-watcher-19', '20181218073223', true),
  ('retail_record', 0, 36862, 382, 271, 36, 1.01, 130, 0, 0, 0, 27139, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-watcher-19', '20181218073223', true),
  ('retail_record', 0, 36862, 382, 271, 55, -46.63, 158, 0, 0, 0, 27139, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-watcher-19', '20181218073223', true),
  ('retail_record', 0, 36862, 382, 271, 100, -45.79, 179, 0, 0, 0, 27139, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-watcher-19', '20181218073223', true),
  ('retail_record', 0, 36862, 382, 271, 117, -16.3, 308, 0, 0, 0, 27139, 0, 586, 586, 0, 0, 'http://www.jabbithole.com:80/npcs/thundercall-storm-watcher-19', '20181218073223', true),
  ('client', 10, 24675, 1263, 1692, -1105.26, -693.55, -425.68, 0, 0, 0, 22830, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 24675, 1263, 1692, -1022.7, -689.01, -384.81, 0, 0, 0, 22830, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 24675, 1263, 1692, -974.11, -690.85, -384.49, 0, 0, 0, 22830, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 24675, 1263, 1692, -896.22, -693.53, -453.05, 0, 0, 0, 22830, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 24675, 1263, 1692, -868.46, -690.45, -478.76, 0, 0, 0, 22830, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 10, 24679, 1263, 1220, 197.5, -934.81, -366, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 223, -935.03, -364, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 268, -945.4, -399, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 284, -947.22, -394, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 293, -948.22, -442, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 310.65, -947.78, -403.65, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 429, -975.22, -392, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 440, -973.59, -412, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 454.5, -968.87, -481, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 486.5, -972.9, -418, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 501, -969.81, -439, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 10, 24679, 1263, 1220, 531, -978.47, -396, 0, 0, 0, 22572, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-foe-sack-20', '20160409205354', true),
  ('retail_record', 0, 24680, 1263, 1270, -334, -854.13, -472, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -333, -854.16, -472, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -318, -832.36, -626, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -294, -851.14, -547, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -287, -832.19, -702, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -281, -831.62, -679, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1220, -278, -832.58, -649, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -268, -869.79, -448, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -265, -850.58, -594, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -261, -869.79, -527, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -248, -832.41, -720, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -247, -831.83, -722, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -237, -850.56, -571, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1220, -227, -869.73, -510, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -224, -870.05, -456, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1220, -220, -869.6, -500, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -211, -832.65, -741, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -209, -832.62, -750, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -167, -870.33, -493, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -158, -871.49, -482, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('retail_record', 0, 24680, 1263, 1270, -90, -878.32, -484, 0, 0, 0, 23825, 0, 546, 546, 0, 0, 'http://www.jabbithole.com/npcs/gold-infused-lava-node-72', '20150417070754', true),
  ('client', 10, 25230, 1263, 1272, -1323.93, -726.99, -797.61, 0, 0, 0, 24886, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 25230, 1263, 1272, -1273.53, -689.78, -375.16, 0, 0, 0, 24886, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 25230, 1263, 1272, -1244.41, -704.16, -459.49, 0, 0, 0, 24886, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 10, 43171, 1271, 1554, 4081, -792.43, -2765, 0, 0, 0, 21780, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lifeweaver-tech-cluster-85', '20160411004317', true),
  ('retail_record', 10, 43171, 1271, 1554, 4315, -780, -2533, 0, 0, 0, 21780, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lifeweaver-tech-cluster-85', '20160411004317', true),
  ('retail_record', 10, 43171, 1271, 1554, 4371, -776.45, -2664, 0, 0, 0, 21780, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lifeweaver-tech-cluster-85', '20160411004317', true),
  ('retail_record', 0, 43173, 1271, 1556, 4779, -796.52, -3297, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('retail_record', 0, 43173, 1271, 1556, 4798, -788.71, -3194, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('bezgelor_guess', 0, 43173, 1271, 1556, 4831.58, -797.96, -3365.67, 0, 0, 0, 28762, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 0, 43173, 1271, 1556, 4839, -785.52, -3443, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('bezgelor_guess', 0, 43173, 1271, 1556, 4853.98, -797.09, -3264.65, 0, 0, 0, 28762, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 0, 43173, 1271, 4804, 4932, -780.34, -3163, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('retail_record', 0, 43173, 1271, 1556, 4938, -763.09, -3338, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('retail_record', 0, 43173, 1271, 4804, 4980, -780.77, -3469, 0, 0, 0, 28762, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/torine-totem-of-flame-85', '20160410232957', true),
  ('client', 0, 29254, 1271, 1556, 4877.32, -797.96, -3318.37, 0, 0, 0, 24811, 0, 978, 978, 0, 0, null, null, false),
  ('retail_record', 0, 29222, 1271, 2260, 4197, -786.41, -3443, 0, 0, 0, 25705, 9522, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-elder-priestess-85', '20160409070129', true),
  ('retail_record', 0, 29222, 1271, 2260, 4230, -787.46, -3462, 0, 0, 0, 25705, 9522, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-elder-priestess-85', '20160409070129', true),
  ('retail_record', 0, 29266, 1271, 2260, 4208, -788.15, -3452, 0, 0, 0, 25705, 9524, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-veteran-swordmaiden-85', '20160409033919', true),
  ('retail_record', 0, 29266, 1271, 2260, 4226, -787.56, -3467, 0, 0, 0, 25705, 9524, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-veteran-swordmaiden-85', '20160409033919', true),
  ('retail_record', 0, 29303, 1271, 1348, 3905, -784.21, -3660, 0, 0, 0, 25705, 9523, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-deathbringer-85', '20160409071207', true),
  ('retail_record', 0, 29303, 1271, 1348, 4037, -807.65, -3706, 0, 0, 0, 25705, 9523, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-deathbringer-85', '20160409071207', true),
  ('retail_record', 0, 29303, 1271, 1348, 4448, -807.96, -3738, 0, 0, 0, 25705, 9523, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-deathbringer-85', '20160409071207', true),
  ('retail_record', 0, 29303, 1271, 1348, 4539, -808.59, -3667, 0, 0, 0, 25705, 9523, 978, 978, 0, 0, 'http://www.jabbithole.com/npcs/corrupted-deathbringer-85', '20160409071207', true),
  ('bezgelor_guess', 0, 28774, 1271, 1554, 4278.82, -794.32, -2668.5, 0, 0, 0, 25603, 0, 978, 978, 0, 0, null, null, false),
  ('client', 0, 29198, 1271, 1555, 3614.76, -807.47, -3067.82, 0, 0, 0, 29555, 0, 978, 978, 0, 0, null, null, false),
  ('retail_record', 0, 32621, 1336, 1661, 121, -787.21, 768, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 125, -787.21, 754, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 125, -787.21, 765, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 127, -787.21, 778, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 132, -787.21, 758, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 152, -772.21, 923, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 162, -772.21, 922, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 168, -772.21, 919, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 172, -772.21, 919, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 173, -772.21, 912, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 4790, 177, -772.21, 912, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 316, -812.21, 805, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1661, 318, -812.21, 801, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 459, -858.96, 816, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 462, -858.96, 829, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 463, -858.96, 820, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 466, -858.96, 817, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 467, -858.96, 828, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 469, -858.96, 821, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 472, -858.96, 832, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 507, -874.09, 505, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 511, -874.09, 507, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 515, -874.09, 502, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 521, -874.09, 496, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 524, -874.09, 492, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 32621, 1336, 1660, 527, -874.09, 495, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 10, 33334, 1336, 4790, -35, -741.46, 910, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 48, -772.21, 745, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 49, -772.21, 841, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 93, -757.34, 929, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 110, -786.9, 835, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 111, -787.21, 775, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 112, -757.34, 868, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 124, -757.34, 910, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 128, -787.21, 687, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 140, -772.09, 968, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 146, -772.21, 910, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 149, -787.21, 755, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 4790, 177, -787.21, 854, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 203, -799.46, 796, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 227, -814.96, 712, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 257, -814.96, 775, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 274, -814.21, 574, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 284, -787.21, 846, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 305, -813.09, 684, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 330, -811.96, 822, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 10, 33334, 1336, 1661, 407, -810.34, 585, 0, 0, 0, 22477, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-war-supplies-21', '20170914133914', true),
  ('retail_record', 32, 33155, 1336, 1660, 463, -871.28, 859, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 489, -831.84, 386, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 490, -872.74, 940, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 532, -873.34, 559, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 4789, 540, -873.4, 789, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 541, -872.75, 775, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 575, -860.53, 702, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 687, -871.71, 588, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 4789, 693, -872.83, 883, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 4789, 693, -872.68, 889, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 713, -859.58, 777, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 32, 33155, 1336, 1660, 713, -859.58, 782, 0, 0, 0, 21492, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/eldan-schematic-data-storage-21', '20170914145931', true),
  ('retail_record', 10, 33302, 1336, 4790, 77, -755.92, 842, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true),
  ('retail_record', 10, 33302, 1336, 4790, 119, -786.25, 810, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true),
  ('retail_record', 10, 33302, 1336, 4790, 128, -755.92, 895, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true),
  ('retail_record', 10, 33302, 1336, 4790, 163, -786.25, 855, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true),
  ('retail_record', 10, 33302, 1336, 1661, 213, -814, 709, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true),
  ('retail_record', 10, 33302, 1336, 1661, 259, -814, 756, 0, 0, 0, 27226, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/kel-voreth-forge-21', '20170914143221', true);

-- Each goal stands beside the steps. A goal of kind `used` counts the uses of the units its
-- row's TargetGroup lists, `counted` their deaths, and `named` the deaths of the creatures
-- named here: the TargetGroups of 504, 629 and 639 are of sets, which the server matches no
-- unit against, so those name bezgelor's creatures (`bezgelor`).
--
-- When each opens (`source`):
--   - 450 and 456 once Grond's goal (444) has succeeded, 451 and 461 once Drokk's (446), as a
--     community tester of the original game reports (`bezgelor`).
--   - 338 once Thunderfoot's goal (322) has succeeded, a guess that the Molten Cavern's door
--     opens then (`server_choice`).
--   - 554 and 555 with the event, a guess (`server_choice`).
--   - The others with the event, as bezgelor has them.
--
-- Goal 562, of the Lair's Storm Totems, has no row: it needs eight totems, players saw eight,
-- and two of them stand where only the Launch Pads lead, which the server does not run.
insert into content.dungeon_goal
  (objective_id, event_id, position, kind, creature_ids, creature_source, opens_after_id, source)
values
  (450, 161, 2, 'counted', '{}', null, 444, 'bezgelor'),
  (451, 161, 3, 'used', '{}', null, 446, 'bezgelor'),
  (456, 161, 4, 'used', '{}', null, 444, 'bezgelor'),
  (461, 161, 5, 'used', '{}', null, 446, 'bezgelor'),
  (464, 145, 2, 'used', '{}', null, null, 'bezgelor'),
  (554, 145, 3, 'used', '{}', null, null, 'server_choice'),
  (555, 145, 4, 'used', '{}', null, null, 'server_choice'),
  (557, 145, 5, 'counted', '{}', null, null, 'bezgelor'),
  (496, 166, 11, 'used', '{}', null, null, 'bezgelor'),
  (499, 166, 12, 'used', '{}', null, null, 'bezgelor'),
  (504, 166, 13, 'named', '{29254}', 'bezgelor', null, 'bezgelor'),
  (505, 166, 14, 'counted', '{}', null, null, 'bezgelor'),
  (629, 166, 15, 'named', '{28774}', 'bezgelor', null, 'bezgelor'),
  (639, 166, 16, 'named', '{29198}', 'bezgelor', null, 'bezgelor'),
  (333, 148, 4, 'used', '{}', null, null, 'bezgelor'),
  (335, 148, 5, 'used', '{}', null, null, 'bezgelor'),
  (338, 148, 6, 'counted', '{}', null, 322, 'server_choice'),
  (365, 148, 7, 'used', '{}', null, null, 'bezgelor');

-- The server's choice: Bronze is the steps' goals and every optional goal that runs, Silver
-- adds the time bonus and Gold the challenges. While no challenge runs, Gold is every point and
-- Silver is Gold less the cheapest optional goal that pays.
update content.dungeon_event
set medal_bronze = limits.bronze, medal_silver = limits.silver, medal_gold = limits.gold,
  medal_source = 'server_choice'
from (values
  (161, 3500, 5625, 6000),
  (145, 3125, 5250, 5625),
  (166, 6800, 8700, 9000),
  (148, 4000, 6200, 6500)
) as limits (event_id, bronze, silver, gold)
where content.dungeon_event.event_id = limits.event_id;
