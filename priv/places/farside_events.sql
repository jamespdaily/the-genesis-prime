-- Farside's Soldier events (World 1421): the Defend events of quests 7744 (PathSoldierEvent
-- 412) and 7745 (436), and the holdouts of quests 7940 (411), 8006 (438), 6159 (507) and
-- 6463 (508). An event starts at the press of its starter, which stands from the place file
-- `farside`: the Exile Pioneer 38707, the Dominion Settler 38710, the Flamewalker Console
-- 38659, the Flamewalker Summoning Pit 40031 and the Flamethrowers 43720 and 43729. The
-- client's rows give an event's times and wave indexes; these rows give the starter, the 5 s
-- pause after a dead wave, who attacks in each wave and which units an event defends. Each
-- attacker of a Defend event goes for its own unit (`each_defended`).
--
-- Defend events: the Supply Crates (38980) stand where the retail record saw three at each
-- place. The attackers are the three kinds the record saw within 40 of the two markers. How
-- many come, when, the two points and the pause are guesses (`server_choice`). A level is
-- the quest's, kept inside the creature's Creature2 range, and the Spinedragon 38714 is one
-- above it (a guess). A guess that would be harder than the recorded Defend events 293 and
-- 489 has attackers left out: one comes in each of the first two waves.
--
-- 7940 and 8006: the attackers are the Scorch-Foot 38658, the Ember 44516 (both described as
-- holdout creatures of Farside) and the Acolyte Smoke-Seeker 38675, which comes last. The
-- retail record saw all three in Bio-Dome 4 only within 45 of the two markers. How many
-- come, in which wave, the points on the ritual's platform and the pause are guesses. A
-- level is the quest's; 38675 has the level of its retail page.
--
-- 6159 and 6463: the one wave brings the one creature the goal's text names, Corporal Harlock
-- (27395) or Private Paxton (29321), 7 from the flamethrower. The one attacker is worked out
-- from that text and the one wave.
--
-- Heights are the floor the client's files give at the point (`scripts/data/dungeon_scan.py
-- floors`).
--
-- Gap: the counts, the order, the points and the pause of the Defend events of Farside's quests 7744 and 7745 are guesses of this server
-- Gap: the levels of the creatures of the Defend events of Farside's quests 7744 and 7745 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend events of Farside's quests 7744 and 7745 are not played
-- Gap: a Snapperling 38712 of quests 7746 and 7747 stands 2 to 4 from each starter of Farside's Defend events, so it joins their fights
-- Gap: the counts, the order, the points and the pause of the holdouts of Farside's quests 7940 and 8006 are guesses of this server
-- Gap: the levels of the attackers of the holdouts of Farside's quests 7940 and 8006 are guesses of this server
-- Gap: Harlock and Paxton come as attackers of the holdouts of Farside's quests 6159 and 6463 and die; what the game did with them after the fight, and the flamethrower in the player's hands, are not played
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the holdouts of Farside's quests 6159, 6463, 7940 and 8006 are not played

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (412, 38707, 5000, 'each_defended', 'server_choice'),
  (436, 38710, 5000, 'each_defended', 'server_choice'),
  (411, 38659, 5000, 'players', 'server_choice'),
  (438, 40031, 5000, 'players', 'server_choice'),
  (507, 43720, 5000, 'players', 'server_choice'),
  (508, 43729, 5000, 'players', 'server_choice');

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
  (436, 3, 38714, 31, 1421, 2031, 4262, -897.09, -1700, false, 'server_choice'),
  (411, 0, 38658, 31, 1421, 2032, 5055, -988.24, -1291, false, 'server_choice'),
  (411, 0, 38658, 31, 1421, 2032, 5051, -988.24, -1280, false, 'server_choice'),
  (411, 0, 38658, 31, 1421, 2032, 5055, -988.24, -1283, false, 'server_choice'),
  (411, 1, 38658, 31, 1421, 2032, 5055, -988.24, -1291, false, 'server_choice'),
  (411, 1, 38658, 31, 1421, 2032, 5051, -988.24, -1280, false, 'server_choice'),
  (411, 1, 44516, 31, 1421, 2032, 5055, -988.24, -1283, false, 'server_choice'),
  (411, 2, 44516, 31, 1421, 2032, 5055, -988.24, -1291, false, 'server_choice'),
  (411, 2, 44516, 31, 1421, 2032, 5051, -988.24, -1280, false, 'server_choice'),
  (411, 2, 38658, 31, 1421, 2032, 5055, -988.24, -1283, false, 'server_choice'),
  (411, 3, 38675, 32, 1421, 2032, 5055, -988.24, -1291, true, 'server_choice'),
  (438, 0, 38658, 31, 1421, 2032, 5071, -988.24, -1815, false, 'server_choice'),
  (438, 0, 38658, 31, 1421, 2032, 5067, -988.24, -1821, false, 'server_choice'),
  (438, 0, 38658, 31, 1421, 2032, 5072, -988.24, -1824, false, 'server_choice'),
  (438, 1, 38658, 31, 1421, 2032, 5071, -988.24, -1815, false, 'server_choice'),
  (438, 1, 38658, 31, 1421, 2032, 5067, -988.24, -1821, false, 'server_choice'),
  (438, 1, 44516, 31, 1421, 2032, 5072, -988.24, -1824, false, 'server_choice'),
  (438, 2, 44516, 31, 1421, 2032, 5071, -988.24, -1815, false, 'server_choice'),
  (438, 2, 44516, 31, 1421, 2032, 5067, -988.24, -1821, false, 'server_choice'),
  (438, 2, 38658, 31, 1421, 2032, 5072, -988.24, -1824, false, 'server_choice'),
  (438, 3, 38675, 32, 1421, 2032, 5071, -988.24, -1815, true, 'server_choice'),
  (507, 0, 27395, 33, 1421, 1423, 3967.9, -666.96, -6521, true, 'server_choice'),
  (508, 0, 29321, 34, 1421, 1423, 3935.8, -666.96, -6521, true, 'server_choice');
