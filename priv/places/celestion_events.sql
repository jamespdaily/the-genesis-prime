-- Celestion's Soldier holdout events (World 51): quests 6900 (PathSoldierEvent 334) and
-- 6981 (314). An event starts at the press of its starter, which stands from the world
-- data: Creature2 32826 and 32875. The client's rows give an event's times and wave indexes;
-- these rows give the starter, the 5 s pause after a dead wave and who attacks in each wave.
--
-- 6900 (`bezgelor`): the creatures and the pause are bezgelor 35b068943's record of a beta
-- recording. It names no points, so they stand 3 m from the starter (a guess).
--
-- 6981 (`server_choice`): the creatures are the ones whose Creature2 description names the
-- quest. The wave split, the pause and the points are guesses.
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
