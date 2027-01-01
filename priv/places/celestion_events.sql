-- Celestion's Soldier events (World 51): the holdouts of quests 6900 (PathSoldierEvent 334)
-- and 6981 (314), and the Defend event of quest 7000 (316). An event starts at the press of
-- its starter, which stands from the world data: Creature2 32826, 32875 and 33075, the
-- Hitching Post of 7000. The client's rows give an event's times and wave indexes; these rows
-- give the starter, the pause after a dead wave, who attacks in each wave and which units a
-- Defend event defends.
--
-- 6900 (`bezgelor`): the creatures and the pause are bezgelor 35b068943's record of a beta
-- recording. It names no points, so they stand 3 m from the starter (a guess).
--
-- 6981 (`server_choice`): the creatures are the ones whose Creature2 description names the
-- quest. The wave split, the pause and the points are guesses.
--
-- 7000 (`bezgelor`): the creatures, the waves, the 7.8 s pause, where the three defended
-- Rowsdowers stand and the four points (WorldLocation2 25356 to 25359) are bezgelor
-- 35b068943's record of a retail recording (Kirsti, 2014). The attackers go for the players
-- (`players`): the Rowsdowers stand unhurt in the recording. Which point each attacker takes
-- is bezgelor's choice, a guess.
--
-- Heights are the floor the client's files give at the point
-- (`scripts/data/dungeon_scan.py floors`). A level is the quest's, kept inside the
-- creature's Creature2 range (a guess).
--
-- Gap: the record of the holdout of Celestion's quest 6900 is from the beta, and no recording of the released game was found
-- Gap: the points of the attackers of the holdout of Celestion's quest 6900 are guesses of this server
-- Gap: all spoken lines of Celestion's holdouts are not played
-- Gap: the waves, their points and the pause of the holdout of Celestion's quest 6981 are guesses of this server
-- Gap: the levels of the attackers of Celestion's holdouts (quests 6900 and 6981) are guesses of this server, taken from the quest's level
-- Gap: which point each attacker of the Defend event of Celestion's quest 7000 comes from is a guess
-- Gap: in Celestion's quest 7000 the Rowsdowers that followed the player are not the ones that stand at the post, and the mark on the player (Spell4 46151) is not taken at the win
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend event of Celestion's quest 7000 are not played
-- Gap: the levels of the creatures of the Defend event of Celestion's quest 7000 are guesses of this server, taken from the quest's level
--
-- Quest 6995 (PathSoldierEvent 336, 337 and 338) has three Defend events, each started at a
-- Godwood Node (36175, 36181 and 36182) in a cave, whose floor every unit takes. Each
-- defends a Primal Siphon (36201), 3 west of its node. The retail record never saw a
-- Siphon, so its place is a guess. The attackers are the kinds the record saw within 40 of
-- the nodes named here, and Matron Althea (33008) at the third alone. How many come, when,
-- the points and the 5 s pause are guesses (`server_choice`). A guess that would take more
-- of the Siphon's health than the recorded Defend events 293 and 489 do of theirs has one
-- attacker left out of its first wave: at 338 the Swordsister 33924, since with the
-- Manstalker gone instead the event is still the harder one.
--
-- Gap: the counts, the order, the points and the pause of the Defend events of Celestion's quest 6995 are guesses of this server
-- Gap: the client never shows a siphon's health in the Defend events of Celestion's quest 6995 (Creature2 36201, uiFlags bit 0), so its ring in the window stays as the empty form draws it, with the number 44
-- Gap: where each siphon of the Defend events of Celestion's quest 6995 stands is a guess of this server
-- Gap: the levels of the creatures of the Defend events of Celestion's quest 6995 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend events of Celestion's quest 6995 are not played

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (334, 32826, 5000, 'bezgelor'),
  (314, 32875, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (334, 0, 33741, 13, 51, 1757, 3844.4, -837.72, -2456.7, false, 'bezgelor'),
  (334, 0, 33741, 13, 51, 1757, 3847.4, -837.72, -2453.7, false, 'bezgelor'),
  (334, 0, 33741, 13, 51, 1757, 3847.4, -837.72, -2459.7, false, 'bezgelor'),
  (334, 0, 33741, 13, 51, 1757, 3845.3, -837.72, -2458.8, false, 'bezgelor'),
  (334, 1, 33741, 13, 51, 1757, 3844.4, -837.72, -2456.7, false, 'bezgelor'),
  (334, 1, 33741, 13, 51, 1757, 3847.4, -837.72, -2453.7, false, 'bezgelor'),
  (334, 1, 33742, 13, 51, 1757, 3847.4, -837.72, -2459.7, false, 'bezgelor'),
  (334, 2, 33743, 13, 51, 1757, 3844.4, -837.72, -2456.7, false, 'bezgelor'),
  (314, 0, 33469, 11, 51, 301, 3156.4, -937.85, -2344.5, false, 'server_choice'),
  (314, 0, 33469, 11, 51, 301, 3159.4, -937.56, -2341.5, false, 'server_choice'),
  (314, 0, 33469, 11, 51, 301, 3159.4, -937.94, -2347.5, false, 'server_choice'),
  (314, 1, 33467, 11, 51, 301, 3156.4, -937.85, -2344.5, false, 'server_choice'),
  (314, 1, 33469, 11, 51, 301, 3159.4, -937.56, -2341.5, false, 'server_choice'),
  (314, 2, 33468, 11, 51, 301, 3156.4, -937.85, -2344.5, false, 'server_choice'),
  (314, 2, 33470, 11, 51, 301, 3159.4, -937.56, -2341.5, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (316, 33075, 7800, 'players', 'bezgelor');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (316, 1, 33385, 9, 51, 307, 2208.2, -877.44, -1478.5, 'bezgelor'),
  (316, 2, 33385, 9, 51, 307, 2203.3, -877.89, -1487.1, 'bezgelor'),
  (316, 3, 33385, 9, 51, 307, 2208.9, -878.56, -1494.7, 'bezgelor');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (316, 0, 33069, 9, 51, 307, 2187.9, -876.91, -1509.2, false, 'bezgelor'),
  (316, 0, 33069, 9, 51, 307, 2178.6, -876.12, -1493.6, false, 'bezgelor'),
  (316, 0, 33069, 9, 51, 307, 2179.8, -875.76, -1474.5, false, 'bezgelor'),
  (316, 0, 33069, 9, 51, 307, 2191.1, -875.02, -1465.1, false, 'bezgelor'),
  (316, 1, 33070, 9, 51, 307, 2178.6, -876.12, -1493.6, false, 'bezgelor'),
  (316, 1, 33069, 9, 51, 307, 2187.9, -876.91, -1509.2, false, 'bezgelor'),
  (316, 1, 33069, 9, 51, 307, 2191.1, -875.02, -1465.1, false, 'bezgelor');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (336, 36175, 5000, 'each_defended', 'server_choice'),
  (337, 36181, 5000, 'each_defended', 'server_choice'),
  (338, 36182, 5000, 'each_defended', 'server_choice');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (336, 1, 36201, 11, 51, 306, 1912.3, -1082.75, -3433.3, 'server_choice'),
  (337, 1, 36201, 11, 51, 310, 2010.3, -1097.88, -3439.5, 'server_choice'),
  (338, 1, 36201, 11, 51, 306, 2037.2, -1132.28, -3519.3, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (336, 0, 33926, 12, 51, 306, 1906, -1081.7, -3438, false, 'server_choice'),
  (336, 1, 33924, 12, 51, 306, 1903, -1083.07, -3443, false, 'server_choice'),
  (336, 1, 33927, 12, 51, 306, 1906, -1081.7, -3438, false, 'server_choice'),
  (337, 0, 33923, 12, 51, 310, 1995, -1098.19, -3445, false, 'server_choice'),
  (337, 1, 33924, 12, 51, 310, 1995, -1098.19, -3445, false, 'server_choice'),
  (337, 1, 33925, 12, 51, 310, 1998, -1098.08, -3440, false, 'server_choice'),
  (338, 0, 33923, 12, 51, 306, 2015, -1132.25, -3515, false, 'server_choice'),
  (338, 1, 33008, 13, 51, 306, 2015, -1132.25, -3515, false, 'server_choice');
