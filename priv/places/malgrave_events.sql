-- Malgrave's Soldier holdout events (World 1061): quests 7404 (PathSoldierEvent 365), 7372 and
-- 8568 (366) and 7426 (367). An event starts at the press of its starter, which stands from
-- the world data: Creature2 36126, 36163 and 35880. The client's rows give an event's times and
-- wave indexes; these rows give the starter, the pause after a dead wave and who attacks in
-- each wave.
--
-- 7404 (`bezgelor`): the creatures, their points and the pause are bezgelor's record of a
-- retail recording. The points are WorldLocation2 28332 to 28335: southeast, south, west and
-- southwest.
--
-- 7372 and 8568 (`bezgelor`): the same, from a recording of a Dominion character. The points
-- are WorldLocation2 28385 (north), 28383 (middle) and 28384 (south).
--
-- 7426 (`server_choice`): no recording shows it. The attackers are the six Sandthorne kinds the
-- retail record saw within 30 of the Chief Mineralogist (35880), and none between 30 and 45:
-- 35942, 35943, 35944, 35946, 35947 and 36006 with 36007. How many come, in which wave, the
-- 5 s pause and the points 3 from the Mineralogist are guesses; the weakest kinds come first.
--
-- Heights are the floor the client's files give at the point (`scripts/data/dungeon_scan.py
-- floors`). At the southwest point of 7404 they give two, the ground and the top of a gate;
-- the ground is taken. A level is the quest's, kept inside the creature's Creature2 range (a
-- guess).
--
-- Gap: the counts, the order, the points and the pause of the holdout of Malgrave's quest 7426 are guesses of this server
-- Gap: the Perchmaster of the holdout of Malgrave's quest 7404 always comes from the west, though in the recordings it came from two sides
-- Gap: the banner of the holdout of Malgrave's quest 7404, the ring on the ground (Creature2 16585) of Malgrave's holdouts and all their spoken lines are not played
-- Gap: the levels of the attackers of Malgrave's holdouts (quests 7372, 7404, 7426 and 8568) are guesses of this server, taken from the quest's level

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (365, 36126, 10000, 'bezgelor'),
  (366, 36163, 15000, 'bezgelor'),
  (367, 35880, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (365, 0, 36113, 45, 1061, 1939, 2179.3, -774.08, 3092.0, false, 'bezgelor'),
  (365, 1, 36112, 44, 1061, 1939, 2224.4, -780.88, 3086.8, false, 'bezgelor'),
  (365, 1, 36112, 44, 1061, 1939, 2209.4, -780.69, 3106.1, false, 'bezgelor'),
  (365, 1, 36112, 44, 1061, 1939, 2179.3, -774.08, 3092.0, false, 'bezgelor'),
  (365, 2, 36112, 44, 1061, 1939, 2224.4, -780.88, 3086.8, false, 'bezgelor'),
  (365, 2, 36112, 44, 1061, 1939, 2209.4, -780.69, 3106.1, false, 'bezgelor'),
  (365, 2, 36112, 44, 1061, 1939, 2182.8, -778.49, 3066.1, false, 'bezgelor'),
  (365, 2, 36112, 44, 1061, 1939, 2179.3, -774.08, 3092.0, false, 'bezgelor'),
  (365, 3, 36114, 43, 1061, 1939, 2179.3, -774.08, 3092.0, false, 'bezgelor'),
  (365, 3, 36114, 43, 1061, 1939, 2182.8, -778.49, 3066.1, false, 'bezgelor'),
  (365, 4, 36115, 43, 1061, 1939, 2182.8, -778.49, 3066.1, false, 'bezgelor'),
  (366, 0, 37490, 44, 1061, 1946, 2993.7, -842.19, 3673.1, false, 'bezgelor'),
  (366, 0, 37490, 44, 1061, 1946, 2995.0, -842.52, 3679.8, false, 'bezgelor'),
  (366, 0, 37490, 44, 1061, 1946, 2997.3, -842.5, 3684.8, false, 'bezgelor'),
  (366, 1, 37490, 44, 1061, 1946, 2993.7, -842.19, 3673.1, false, 'bezgelor'),
  (366, 1, 37490, 44, 1061, 1946, 2995.0, -842.52, 3679.8, false, 'bezgelor'),
  (366, 1, 37492, 44, 1061, 1946, 2997.3, -842.5, 3684.8, false, 'bezgelor'),
  (366, 2, 37493, 44, 1061, 1946, 2993.7, -842.19, 3673.1, false, 'bezgelor'),
  (366, 2, 37490, 44, 1061, 1946, 2995.0, -842.52, 3679.8, false, 'bezgelor'),
  (366, 2, 37490, 44, 1061, 1946, 2997.3, -842.5, 3684.8, false, 'bezgelor'),
  (366, 3, 36144, 44, 1061, 1946, 2993.7, -842.19, 3673.1, false, 'bezgelor'),
  (366, 3, 36140, 44, 1061, 1946, 2995.0, -842.52, 3679.8, false, 'bezgelor'),
  (366, 3, 36141, 44, 1061, 1946, 2997.3, -842.5, 3684.8, false, 'bezgelor'),
  (367, 0, 35947, 43, 1061, 1929, 1523.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 0, 35947, 43, 1061, 1929, 1517.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 1, 36006, 44, 1061, 1929, 1523.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 1, 36007, 44, 1061, 1929, 1517.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 2, 35947, 43, 1061, 1929, 1523.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 2, 35943, 44, 1061, 1929, 1517.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 3, 36006, 44, 1061, 1929, 1523.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 3, 35946, 44, 1061, 1929, 1517.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 4, 35942, 44, 1061, 1929, 1523.8, -964.97, 3054.8, false, 'server_choice'),
  (367, 4, 35944, 44, 1061, 1929, 1517.8, -964.97, 3054.8, false, 'server_choice');
