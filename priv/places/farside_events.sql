-- Farside's Soldier events (World 1421): the Defend events of quests 7744 (PathSoldierEvent
-- 412) and 7745 (436). An event starts at the press of its starter: the Exile Pioneer 38707
-- and the Dominion Settler 38710, which stand from the place file `farside`, at their goals'
-- markers. The client's rows give an event's times and wave indexes; these rows give the
-- starter, the 5 s pause after a dead wave, who attacks in each wave and which units an
-- event defends. Each attacker goes for its own unit (`each_defended`).
--
-- The Supply Crates (38980) stand where the retail record saw three at each place. The
-- attackers are the three kinds the record saw within 40 of the two markers. How many come,
-- when, the two points and the pause are guesses (`server_choice`). Heights are the floor
-- the client's files give at the point (`scripts/data/dungeon_scan.py floors`). A level is
-- the quest's, kept inside the creature's Creature2 range, and the Spinedragon 38714 is one
-- above it (a guess). A guess that would be harder than the recorded Defend events 293 and
-- 489 has attackers left out: one comes in each of the first two waves.
--
-- Gap: the counts, the order, the points and the pause of the Defend events of Farside's quests 7744 and 7745 are guesses of this server
-- Gap: the levels of the creatures of the Defend events of Farside's quests 7744 and 7745 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend events of Farside's quests 7744 and 7745 are not played
-- Gap: a Snapperling 38712 of quests 7746 and 7747 stands 2 to 4 from each starter of Farside's Defend events, so it joins their fights

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (412, 38707, 5000, 'each_defended', 'server_choice'),
  (436, 38710, 5000, 'each_defended', 'server_choice');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (412, 1, 38980, 29, 1421, 2030, 4278, -908.72, -1381, 'retail_record'),
  (412, 2, 38980, 29, 1421, 2030, 4280, -908.72, -1376, 'retail_record'),
  (412, 3, 38980, 29, 1421, 2030, 4281, -908.56, -1379, 'retail_record'),
  (436, 1, 38980, 29, 1421, 2031, 4264, -897.4, -1707, 'retail_record'),
  (436, 2, 38980, 29, 1421, 2031, 4267, -897.59, -1710, 'retail_record'),
  (436, 3, 38980, 29, 1421, 2031, 4268, -898.09, -1714, 'retail_record');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (412, 0, 38712, 30, 1421, 2030, 4268, -910.22, -1378, false, 'server_choice'),
  (412, 1, 38713, 30, 1421, 2030, 4268, -910.22, -1378, false, 'server_choice'),
  (412, 2, 38712, 30, 1421, 2030, 4268, -910.22, -1378, false, 'server_choice'),
  (412, 2, 38713, 30, 1421, 2030, 4266, -911.78, -1367, false, 'server_choice'),
  (412, 3, 38714, 31, 1421, 2030, 4268, -910.22, -1378, false, 'server_choice'),
  (436, 0, 38712, 30, 1421, 2031, 4262, -897.09, -1700, false, 'server_choice'),
  (436, 1, 38713, 30, 1421, 2031, 4262, -897.09, -1700, false, 'server_choice'),
  (436, 2, 38712, 30, 1421, 2031, 4262, -897.09, -1700, false, 'server_choice'),
  (436, 2, 38713, 30, 1421, 2031, 4264, -900.21, -1725, false, 'server_choice'),
  (436, 3, 38714, 31, 1421, 2031, 4262, -897.09, -1700, false, 'server_choice');
