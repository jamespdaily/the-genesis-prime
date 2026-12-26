-- The creatures, doors, exit portal and lift console of Skullcano (world 1263), which has no
-- creature before these rows. Its boat, Creature2 32444, is the world database's row, as the
-- Ruins of Kel Voreth's entrance is, and is not here.
--
-- Every row: faction is its Creature2 row's factionId, display and outfit the first entry of
-- its display group and of its outfit group. Guess: it faces rotation 0 (a prop keeps its
-- own). Guess: its area is that of the nearest WorldLocation2 row of its world whose
-- worldZoneId is a WorldZone row.
--
-- Bosses (`client`), each at the x and z of a goal's anchor, y the client's floor there.
-- Guess: a boss stands on its anchor. Thunderfoot 24475 (WorldLocation2 18091), Octog 24486
-- (18092), Mordechai 24489 (18093), and the optional Tugga 24493 (18090) and Gruh'ar 24490
-- (19718).
--
-- Ordinary creatures (`retail_record` with its page): Jabbithole's sightings on the maps
-- "Skullcano Island", "Skullcano: Golden Cave" and "Skullcano: Molten Cavern". The sighting
-- with the most others within 20 takes them as one place, again until none is left. A place
-- with 5 sightings or more has one creature, of the name seen most there, at the sighting of
-- that name's most seen page nearest the place's middle. Its row is the level 35 Creature2
-- row of that name that is no veteran's and no holdout's. Boss helpers (and Razooki, the
-- Redmoon Chaingun and the Feralclaw Cub of a Wilderrun quest) are left out.
--
-- y is the client's floor at the place (ground, structures, layouts and props) that a walk
-- from the dungeon's start, or from the lift's landing, comes near. The walk, on a grid of
-- 2 m, climbs floors and passes through walls. Where a place has several such floors, it
-- takes the one nearest in height to the nearest place with one floor, so the cave creatures
-- stand in their caves. Guess: the radius 20, the least count 5 and that choice of floor.
--
-- Doors (`client`, unit type 4): each claims one prop by the prop's id, on the world's own
-- socket 0, at the prop's place (test/fixture/dungeon_props.tsv). Guess, every one: which
-- creature stands at which prop. No row of the client ties the two:
--   32942 "e340 - Cave Door"      the two branch doors, matched by its name
--   32943 "Mordechai Door"        the iris door before Mordechai, matched by its name
--   44332 "Generic Boss Door"     the wall by Octog
-- When each opens is the event's rule (genesis_prime/data/world/dungeon_event).
--
-- Exit portal (`client`, unit type 14): 40772 at WorldLocation2 51101. Guess: that the exit
-- stands there.
--
-- Lift console (`server_choice`, unit type 10): the client's "Hauling Platform Console",
-- 25368 (`Creature2.25368`). Guess: it stands on the planks near Octog, y the client's floor:
-- the lift's own row, WorldLocation2 18879, has no floor at its height.
--
-- Gap: 1 of the 80 places, a Redmoon Gold Hoarder's at (-497, -976), is on a cliff's edge
-- where the walk found no floor, so no creature stands there; the player meets no patrols
-- and no boss helpers.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 24475, 1263, 4793, 153.87, -922.25, -519.82, 0, 0, 0, 21318, 0, 242, 242, 0, 0, null, null, false),
  ('client', 0, 24486, 1263, 4794, -670.81, -877.17, -1003.24, 0, 0, 0, 27290, 0, 390, 390, 0, 0, null, null, false),
  ('client', 0, 24489, 1263, 1912, -787.34, -692.7, -457.93, 0, 0, 0, 25255, 0, 390, 390, 0, 0, null, null, false),
  ('client', 0, 24490, 1263, 1272, -1187.18, -692.03, -360.55, 0, 0, 0, 32722, 0, 390, 390, 0, 0, null, null, false),
  ('client', 0, 24493, 1263, 1220, 508.51, -978.86, -367.9, 0, 0, 0, 27916, 0, 868, 868, 0, 0, null, null, false),
  ('retail_record', 0, 24494, 1263, 1220, 219, -935.78, -383, 0, 0, 0, 23124, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-doomcaller-20-veteran', '20181218073101', true),
  ('retail_record', 0, 24494, 1263, 1220, 339, -951.87, -423, 0, 0, 0, 23124, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-doomcaller-20', '20171201094757', true),
  ('retail_record', 0, 24494, 1263, 1220, 358, -950.84, -451, 0, 0, 0, 23124, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-doomcaller-20-veteran', '20181218073101', true),
  ('retail_record', 0, 24494, 1263, 1220, 457, -968.31, -469, 0, 0, 0, 23124, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-doomcaller-20-veteran', '20181218073101', true),
  ('retail_record', 0, 24494, 1263, 1220, 486, -969.84, -450, 0, 0, 0, 23124, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-doomcaller-20', '20171201094757', true),
  ('retail_record', 0, 24495, 1263, 1220, 286, -948.09, -414, 0, 0, 0, 22894, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-hexweaver-20-veteran', '20160409063129', true),
  ('retail_record', 0, 24495, 1263, 1220, 395, -957.72, -352, 0, 0, 0, 22894, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-hexweaver-20', '20180129055121', true),
  ('retail_record', 0, 24498, 1263, 1220, 173, -918.47, -462, 0, 0, 0, 23165, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-curseblade-20-veteran', '20170902081321', true),
  ('retail_record', 0, 24498, 1263, 1220, 306, -947.84, -396, 0, 0, 0, 23165, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-curseblade-20-veteran', '20170902081321', true),
  ('retail_record', 0, 24498, 1263, 1220, 435, -974.97, -397, 0, 0, 0, 23165, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-curseblade-20-veteran', '20170902081321', true),
  ('retail_record', 0, 24499, 1263, 1220, 226, -934.09, -452, 0, 0, 0, 22003, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-blightmask-20-veteran', '20181218072633', true),
  ('retail_record', 0, 24499, 1263, 1220, 253, -938.65, -430, 0, 0, 0, 22003, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-blightmask-20', '20170902083144', true),
  ('retail_record', 0, 24499, 1263, 1220, 270, -943.47, -428, 0, 0, 0, 22003, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-blightmask-20', '20170902083144', true),
  ('retail_record', 0, 24499, 1263, 1220, 319, -949.97, -470, 0, 0, 0, 22003, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/grim-grim-blightmask-20-veteran', '20181218072633', true),
  ('retail_record', 0, 24499, 1263, 1220, 425, -971.15, -419, 0, 0, 0, 22003, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/grim-grim-blightmask-20', '20170902083144', true),
  ('retail_record', 0, 24510, 1263, 1271, -510, -857.09, -1063, 0, 0, 0, 32742, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-jailor-20-veteran', '20181115091929', true),
  ('retail_record', 0, 24510, 1263, 1271, -364, -843.59, -914, 0, 0, 0, 32742, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-jailor-20-veteran', '20181115091929', true),
  ('retail_record', 0, 24510, 1263, 1271, -321, -834.28, -964, 0, 0, 0, 32742, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-jailor-20-veteran', '20181115091929', true),
  ('retail_record', 0, 24512, 1263, 1271, -540, -864.71, -1074, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20-veteran', '20181117045757', true),
  ('retail_record', 0, 24512, 1263, 1271, -471, -892.21, -959, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20', '20180129064903', true),
  ('retail_record', 0, 24512, 1263, 1271, -419, -844.71, -935, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20', '20180129064903', true),
  ('retail_record', 0, 24512, 1263, 1271, -348, -841.01, -942, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20', '20180129064903', true),
  ('retail_record', 0, 24512, 1263, 1271, -287, -834.53, -927, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20', '20180129064903', true),
  ('retail_record', 0, 24512, 1263, 1271, -259, -833.65, -931, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-guardian-20', '20180129064903', true),
  ('retail_record', 0, 24512, 1263, 1271, -199, -830.84, -857, 0, 0, 0, 32734, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-gold-guardian-72-veteran', '20170902093214', true),
  ('retail_record', 0, 24514, 1263, 4794, -600, -871.9, -1033, 0, 0, 0, 32729, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-hoarder-20-veteran', '20181218065139', true),
  ('retail_record', 0, 24514, 1263, 1271, -544, -864.84, -1039, 0, 0, 0, 32729, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-hoarder-20-veteran', '20181218065139', true),
  ('retail_record', 0, 24514, 1263, 4794, -528, -857.49, -989, 0, 0, 0, 32729, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-gold-hoarder-20', '20170902070640', true),
  ('retail_record', 0, 24514, 1263, 1271, -437, -892.21, -953, 0, 0, 0, 32729, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-hoarder-20-veteran', '20181218065139', true),
  ('retail_record', 0, 24514, 1263, 1271, -390, -844.84, -937, 0, 0, 0, 32729, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-gold-hoarder-20-veteran', '20181218065139', true),
  ('retail_record', 0, 24578, 1263, 1272, -1194, -703.94, -461, 0, 0, 0, 32713, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-cannoneer-20-veteran', '20181218072512', true),
  ('retail_record', 0, 24578, 1263, 1271, -511, -856.59, -1014, 0, 0, 0, 32713, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-cannoneer-20-veteran', '20181218072512', true),
  ('retail_record', 0, 24579, 1263, 1272, -1250, -704.96, -466, 0, 0, 0, 32730, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-sniper-20', '20170915213956', true),
  ('retail_record', 0, 24579, 1263, 1272, -1197, -708.33, -544, 0, 0, 0, 32730, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-sniper-20-veteran', '20170915210322', true),
  ('retail_record', 0, 24579, 1263, 1220, -1122, -693.61, -353, 0, 0, 0, 32730, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-sniper-73', '20170915073921', true),
  ('retail_record', 0, 24580, 1263, 1272, -1243, -705.9, -522, 0, 0, 0, 32740, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-furyspitter-20', '20170915070520', true),
  ('retail_record', 0, 24580, 1263, 1272, -1230, -707.33, -534, 0, 0, 0, 32740, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-furyspitter-20-veteran', '20181114200136', true),
  ('retail_record', 0, 24580, 1263, 1272, -1216, -714.9, -721, 0, 0, 0, 32740, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-furyspitter-20-veteran', '20181114200136', true),
  ('retail_record', 0, 24580, 1263, 1272, -1206, -691.4, -361, 0, 0, 0, 32740, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-furyspitter-20', '20170915070520', true),
  ('retail_record', 0, 24580, 1263, 1272, -1156, -691.61, -357, 0, 0, 0, 32740, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-furyspitter-73-veteran', '20160409091612', true),
  ('retail_record', 0, 24581, 1263, 1272, -1286, -704.96, -545, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-20-veteran', '20170622080725', true),
  ('retail_record', 0, 24581, 1263, 1272, -1255, -720.58, -658, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-necromancer-20', '20170914181435', true),
  ('retail_record', 0, 24581, 1263, 1272, -1246, -720.4, -635, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-necromancer-20', '20170914181435', true),
  ('retail_record', 0, 24581, 1263, 1272, -1245, -721.96, -681, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-20-veteran', '20170622080725', true),
  ('retail_record', 0, 24581, 1263, 1692, -1118, -693.5, -398, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73-veteran', '20181218073409', true),
  ('retail_record', 0, 24581, 1263, 1692, -1109, -693.45, -429, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73-veteran', '20181218073409', true),
  ('retail_record', 0, 24581, 1263, 1692, -1028, -694.19, -502, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73', '20171201095016', true),
  ('retail_record', 0, 24581, 1263, 1692, -964, -693, -448, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73', '20171201095016', true),
  ('retail_record', 0, 24581, 1263, 1692, -959, -693.42, -422, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73', '20171201095016', true),
  ('retail_record', 0, 24581, 1263, 1692, -952, -693.42, -470, 0, 0, 0, 32739, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-necromancer-73-veteran', '20181218073409', true),
  ('retail_record', 0, 24618, 1263, 1272, -1295, -720.15, -636, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-crusher-20', '20170903014138', true),
  ('retail_record', 0, 24618, 1263, 1272, -1274, -720.58, -702, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-crusher-20-veteran', '20181115204923', true),
  ('retail_record', 0, 24618, 1263, 1272, -1258, -705.58, -481, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-crusher-20', '20170903014138', true),
  ('retail_record', 0, 24618, 1263, 1272, -1187, -708.33, -569, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-crusher-20-veteran', '20181115204923', true),
  ('retail_record', 0, 24618, 1263, 1692, -1112, -693.49, -465, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-crusher-73-veteran', '20170903022344', true),
  ('retail_record', 0, 24618, 1263, 1692, -1018, -693.83, -401, 0, 0, 0, 32733, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-crusher-73-veteran', '20170903022344', true),
  ('retail_record', 0, 25561, 1263, 1271, -601, -862.4, -1068, 0, 0, 0, 25050, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-razortail-20', '20171201094220', true),
  ('retail_record', 0, 25561, 1263, 1271, -401, -844.4, -976, 0, 0, 0, 25050, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-razortail-20', '20171201094220', true),
  ('retail_record', 0, 25561, 1263, 1271, -314, -834.3, -933, 0, 0, 0, 25050, 0, 390, 390, 0, 0, 'http://www.jabbithole.com:80/npcs/redmoon-razortail-20', '20171201094220', true),
  ('retail_record', 0, 25564, 1263, 1220, 193, -927.47, -458, 0, 0, 0, 23775, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/ravenous-razorbeak-20-veteran', '20181117053217', true),
  ('retail_record', 0, 25564, 1263, 1220, 306, -949.22, -431, 0, 0, 0, 23775, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/ravenous-razorbeak-20-veteran', '20181117053217', true),
  ('retail_record', 0, 25564, 1263, 1220, 368, -954.47, -402, 0, 0, 0, 23775, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/ravenous-razorbeak-20-veteran', '20181117053217', true),
  ('retail_record', 0, 25564, 1263, 1220, 385, -955.94, -375, 0, 0, 0, 23775, 0, 868, 868, 0, 0, 'http://www.jabbithole.com:80/npcs/ravenous-razorbeak-20', '20181129000735', true),
  ('retail_record', 0, 37751, 1263, 1272, -1310, -717.8, -740, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20-veteran', '20170911212219', true),
  ('retail_record', 0, 37751, 1263, 1272, -1302, -772.65, -789, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20-veteran', '20170911212219', true),
  ('retail_record', 0, 37751, 1263, 1272, -1283, -700.68, -467, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20-veteran', '20170911212219', true),
  ('retail_record', 0, 37751, 1263, 1272, -1259, -695.4, -416, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20', '20170915070635', true),
  ('retail_record', 0, 37751, 1263, 1272, -1253, -690.86, -439, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20-veteran', '20170911212219', true),
  ('retail_record', 0, 37751, 1263, 1272, -1215, -719.18, -619, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-20-veteran', '20170911212219', true),
  ('retail_record', 0, 37751, 1263, 1692, -909, -693.24, -473, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-73-veteran', '20160409095647', true),
  ('retail_record', 0, 37751, 1263, 1692, -889, -693.49, -472, 0, 0, 0, 32732, 0, 390, 390, 0, 0, 'http://www.jabbithole.com/npcs/redmoon-wrestler-73', '20160409081247', true),
  ('retail_record', 0, 39336, 1263, 1220, -291, -850.56, -579, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72-veteran', '20160409094930', true),
  ('retail_record', 0, 39336, 1263, 1220, -285, -832.38, -651, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72', '20170911221152', true),
  ('retail_record', 0, 39336, 1263, 1270, -268, -831.04, -690, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72', '20170911221152', true),
  ('retail_record', 0, 39336, 1263, 1270, -244, -869.95, -461, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72', '20170911221152', true),
  ('retail_record', 0, 39336, 1263, 1270, -218, -869.46, -487, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72-veteran', '20160409094930', true),
  ('retail_record', 0, 39336, 1263, 1220, -211, -869.41, -503, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-20-veteran', '20160409205827', true),
  ('retail_record', 0, 39336, 1263, 1270, -170, -868.2, -503, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-20-veteran', '20160409205827', true),
  ('retail_record', 0, 39336, 1263, 1270, -128, -868.96, -482, 0, 0, 0, 22887, 0, 868, 868, 0, 0, 'http://www.jabbithole.com/npcs/flame-crazed-grim-grim-72-veteran', '20160409094930', true),
  ('client', 4, 32942, 1263, 4793, 74.88, -921.86, -534.23, 0, 0, 0, 21526, 0, 219, 219, 1138004, 0, null, null, false),
  ('client', 4, 32942, 1263, 4793, 104.7, -920.49, -552.07, 0, 0, 0, 21526, 0, 219, 219, 1138023, 0, null, null, false),
  ('client', 4, 32943, 1263, 1220, -834.74, -697.6, -463.94, 0, 0, 0, 21526, 0, 219, 219, 1383494, 0, null, null, false),
  ('client', 4, 44332, 1263, 4794, -600.72, -867.77, -1032.16, 0, 0, 0, 21780, 0, 219, 219, 2699142, 0, null, null, false),
  ('client', 14, 40772, 1263, 1912, -704.56, -692.73, -411.29, 0, 0, 0, 26914, 0, 219, 219, 0, 0, null, null, false),
  ('server_choice', 10, 25368, 1263, 4794, -690, -875.99, -1000, 0, 0, 0, 23789, 0, 219, 219, 0, 0, null, null, false);
