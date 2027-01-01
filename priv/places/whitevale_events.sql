-- Whitevale's Soldier holdout events (World 51): quests 5078 (PathSoldierEvent 100), 5387
-- (391), 5452 (136), 5655 (155, 163 and 164) and 5724 (162, 165 and 173). An event starts at
-- the press of its starter: Creature2 20025, 37379 and the flares 24615, 34196, 34197,
-- 25039, 34206 and 34207 stand from the world data, 23394 from a migration, at its goal's
-- marker. A player is in one event at a time, so a quest's three flares are done one after
-- another. The client's rows give an event's times and wave indexes; these rows give the
-- starter, the 5 s pause after a dead wave and who attacks in each wave.
--
-- Every wave here is a guess (`server_choice`). The creatures of 5078 and 5452 were seen
-- there in retail; those of 5387 and the zombie 25235 of 5655 and 5724 are guesses too. How
-- many come, when, and the points of their holdouts, 3 m from the starter, are guesses.
-- Heights are the floor the client's files give at the point
-- (`scripts/data/dungeon_scan.py floors`); 20025's terminal stands in a house, so its
-- attackers take the house's floor.
--
-- A level is the quest's, kept inside the creature's Creature2 range (a guess): the Initiate
-- 22457 is 26, three above its quest, and the zombie 25235 is 27, two above.
--
-- A guess that a player would find harder than every recorded event has one attacker left
-- out: a Saboteur of 5078's second wave and a zombie of each flare's second wave.
--
-- The giants 34203 and 34237 are the next goal of 5655 and 5724, a kill, and are no part of
-- an event.
--
-- Gap: the attackers, the waves, their points and the pause of the holdouts of Whitevale's quests 5078, 5387, 5452, 5655 and 5724 are guesses of this server
-- Gap: all spoken lines of Whitevale's holdouts are not played
-- Gap: the levels of the attackers of Whitevale's holdouts (quests 5078, 5387, 5452, 5655 and 5724) are guesses of this server, taken from the quest's level
--
-- Quest 5029 (PathSoldierEvent 226) is a Defend event. No client row names its starter: this
-- server takes Commander Raxen (Creature2 20078), who stands on the goal's marker
-- (WorldLocation2 14881) and gives the quest (a guess). He has no activate spell, so a talk
-- with him starts the event. The Fuel Tanks (21746) and their four places are the retail
-- record's; the record calls them friendly to the Exile, as 21746's faction 171 is. The
-- Freebots are the kinds the record saw within 40 of Raxen. How many come, when, the two
-- points and the 5 s pause are guesses (`server_choice`).
--
-- Gap: that a talk with Commander Raxen starts the Defend event of Whitevale's quest 5029 is a guess of this server
-- Gap: the counts, the order, the points and the pause of the Defend event of Whitevale's quest 5029 are guesses of this server
-- Gap: the levels of the creatures of the Defend event of Whitevale's quest 5029 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend event of Whitevale's quest 5029 are not played
--
-- Quest 5826 (PathSoldierEvent 185), both sides: the press of the Augmentation Core Terminal
-- (Creature2 26268, which stands from the world data) is its goal 8913 and starts the
-- holdout of goal 8755. The attackers are the three kinds whose descriptions in the client
-- name the holdout: six Malfunctioning X426 Probes (25995, "x6"), two Soulcore Cohorts
-- (40827, "x2") and Soulcore Harbringer Sveltla (26005, the boss), each at the one level its
-- Creature2 row gives. Which of the client's three waves each is in, the points, within
-- 12 m of the terminal on its platform, and the 5 s pause are guesses (`server_choice`).
--
-- Gap: the order of the waves, their points, the pause and the levels of the holdout of Whitevale's quest 5826 are guesses of this server
-- Gap: Metal Maw Prime, whose dome quest 5827 leads to, and the dome do not work

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (100, 20025, 5000, 'server_choice'),
  (391, 37379, 5000, 'server_choice'),
  (136, 23394, 5000, 'server_choice'),
  (155, 24615, 5000, 'server_choice'),
  (163, 34196, 5000, 'server_choice'),
  (164, 34197, 5000, 'server_choice'),
  (162, 25039, 5000, 'server_choice'),
  (165, 34206, 5000, 'server_choice'),
  (173, 34207, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (100, 0, 20452, 23, 51, 240, 4512.8, -912.8, -772.9, false, 'server_choice'),
  (100, 1, 20452, 23, 51, 240, 4512.8, -912.8, -772.9, false, 'server_choice'),
  (100, 2, 20452, 23, 51, 240, 4512.8, -912.8, -772.9, false, 'server_choice'),
  (100, 2, 20452, 23, 51, 240, 4510.7, -912.79, -772.0, false, 'server_choice'),
  (391, 0, 23098, 23, 51, 1160, 1385.4, -982.18, 117.7, false, 'server_choice'),
  (391, 1, 23098, 23, 51, 1160, 1385.4, -982.18, 117.7, false, 'server_choice'),
  (391, 1, 37428, 23, 51, 1160, 1379.4, -981.7, 117.7, false, 'server_choice'),
  (391, 2, 23098, 23, 51, 1160, 1385.4, -982.18, 117.7, false, 'server_choice'),
  (391, 2, 37428, 23, 51, 1160, 1379.4, -981.7, 117.7, false, 'server_choice'),
  (391, 3, 23098, 23, 51, 1160, 1385.4, -982.18, 117.7, false, 'server_choice'),
  (391, 3, 37428, 23, 51, 1160, 1379.4, -981.7, 117.7, false, 'server_choice'),
  (136, 0, 22457, 26, 51, 1151, 2031.4, -960.22, -761.8, false, 'server_choice'),
  (136, 0, 22458, 23, 51, 1151, 2025.4, -960.22, -761.8, false, 'server_choice'),
  (155, 0, 25235, 27, 51, 1251, 3975.2, -966.1, 232.3, false, 'server_choice'),
  (155, 1, 25235, 27, 51, 1251, 3975.2, -966.1, 232.3, false, 'server_choice'),
  (163, 0, 25235, 27, 51, 1251, 3987.8, -969.08, 175.4, false, 'server_choice'),
  (163, 1, 25235, 27, 51, 1251, 3987.8, -969.08, 175.4, false, 'server_choice'),
  (164, 0, 25235, 27, 51, 1251, 4027.3, -966.03, 132.4, false, 'server_choice'),
  (164, 1, 25235, 27, 51, 1251, 4027.3, -966.03, 132.4, false, 'server_choice'),
  (162, 0, 25235, 27, 51, 1965, 3567.5, -970.44, 145.1, false, 'server_choice'),
  (162, 1, 25235, 27, 51, 1965, 3567.5, -970.44, 145.1, false, 'server_choice'),
  (165, 0, 25235, 27, 51, 1965, 3543.2, -970.63, 298.4, false, 'server_choice'),
  (165, 1, 25235, 27, 51, 1965, 3543.2, -970.63, 298.4, false, 'server_choice'),
  (173, 0, 25235, 27, 51, 1249, 3494.0, -965.6, 149.8, false, 'server_choice'),
  (173, 1, 25235, 27, 51, 1249, 3494.0, -965.6, 149.8, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (226, 20078, 5000, 'each_defended', 'server_choice');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (226, 1, 21746, 18, 51, 1092, 5357, -851.21, -1264, 'retail_record'),
  (226, 2, 21746, 18, 51, 1092, 5360, -851.21, -1273, 'retail_record'),
  (226, 3, 21746, 18, 51, 1092, 5366, -850.9, -1255, 'retail_record'),
  (226, 4, 21746, 18, 51, 1092, 5371, -851.21, -1275, 'retail_record');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (226, 0, 20156, 23, 51, 1092, 5377, -851.46, -1230, false, 'server_choice'),
  (226, 0, 20156, 23, 51, 1092, 5380, -851.46, -1268, false, 'server_choice'),
  (226, 1, 20156, 23, 51, 1092, 5377, -851.46, -1230, false, 'server_choice'),
  (226, 1, 20156, 23, 51, 1092, 5380, -851.46, -1268, false, 'server_choice'),
  (226, 2, 20156, 23, 51, 1092, 5377, -851.46, -1230, false, 'server_choice'),
  (226, 2, 21650, 23, 51, 1092, 5380, -851.46, -1268, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (185, 26268, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (185, 0, 25995, 26, 51, 1315, 2183.1, -999.61, 427.0, false, 'server_choice'),
  (185, 0, 25995, 26, 51, 1315, 2178.1, -999.6, 425.7, false, 'server_choice'),
  (185, 0, 25995, 26, 51, 1315, 2188.1, -999.6, 425.7, false, 'server_choice'),
  (185, 0, 25995, 26, 51, 1315, 2180.0, -999.61, 428.0, false, 'server_choice'),
  (185, 0, 25995, 26, 51, 1315, 2186.0, -999.6, 428.0, false, 'server_choice'),
  (185, 0, 25995, 26, 51, 1315, 2183.1, -999.6, 423.0, false, 'server_choice'),
  (185, 1, 40827, 27, 51, 1315, 2174.4, -999.6, 422.0, false, 'server_choice'),
  (185, 1, 40827, 27, 51, 1315, 2191.8, -999.6, 422.0, false, 'server_choice'),
  (185, 2, 26005, 28, 51, 1315, 2183.1, -999.61, 427.0, true, 'server_choice');
