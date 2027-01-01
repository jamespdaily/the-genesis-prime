-- Auroria's Soldier holdout events (World 22): quests 5630 (PathSoldierEvent 156), 6706
-- (300) and 6776 (304). An event starts at the press of its starter, which stands from the
-- world data: Creature2 24398, 30968 and 32206. The client's rows give an event's times and
-- wave indexes; these rows give the starter, the 5 s pause after a dead wave and who
-- attacks in each wave.
--
-- 5630 (`bezgelor`): the creatures, their points and the pause are bezgelor 35b068943's
-- record of a retail recording. The points are WorldLocation2 17939 (northeast), 17940
-- (southeast), 17941 (northwest) and 17942 (southwest).
--
-- 6706 and 6776 (`server_choice`): the creatures are the ones whose Creature2 description
-- names the quest. How many come, when, and the points 3 m from the starter are guesses.
-- The drums of 6706 stand 466 m from its goal's marker; the attackers come at the drums,
-- where the player presses. 6776's PathSoldierEventWave rows are six of wave 0, six of wave
-- 1 and two of wave 2, and the count of rows was the guess of its attackers. That guess is
-- harder than every recorded event, so its two first waves hold four each: two troopers
-- 31969 are left out of each.
-- Heights are the floor the client's files give at the point
-- (`scripts/data/dungeon_scan.py floors`).
--
-- A level is the quest's, kept inside the creature's Creature2 range (a guess).
--
-- Gap: the delays of 0.5 to 1 s before the attackers of the holdout of Auroria's quest 5630, and of 1.2 s before its boss, are dropped
-- Gap: the ring on the ground (Creature2 16585), Agent Marcus, what Master Rodaeus does after the win and all spoken lines of Auroria's holdouts are not played
-- Gap: the waves, their points and the pause of the holdouts of Auroria's quests 6706 and 6776 are guesses of this server, and so is the place where the attackers of quest 6706 come
-- Gap: the levels of the attackers of Auroria's holdouts (quests 5630, 6706 and 6776) are guesses of this server, taken from the quest's level
--
-- Quest 6421 (PathSoldierEvent 254) is a Defend event. Its starter 28632 stands from
-- migration 0201 at the goal's marker (WorldLocation2 22094). It defends the researcher
-- 28636, one, at a guessed place. The XT-9 kinds are ones the retail record saw within 45 of
-- the marker; it saw four, and the Augmentor 28648 does not come. Some of them may belong to the land round it. How many come,
-- when, the two points and the 5 s pause are guesses (`server_choice`). A guess that would
-- take more of the defended unit's health than the recorded Defend events 293 and 489 do has
-- attackers left out, the weakest first: one comes in each wave.
--
-- Gap: the counts, the order, the points and the pause of the Defend event of Auroria's quest 6421 are guesses of this server
-- Gap: the client calls the researcher of the Defend event of Auroria's quest 6421 an escapee, and here one stands still, at a guessed place
-- Gap: the levels of the creatures of the Defend event of Auroria's quest 6421 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend event of Auroria's quest 6421 are not played

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (156, 24398, 5000, 'bezgelor'),
  (300, 30968, 5000, 'server_choice'),
  (304, 32206, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (156, 0, 24367, 14, 22, 1229, -2654.47, -880.46, -1744.96, false, 'bezgelor'),
  (156, 0, 24367, 14, 22, 1229, -2649.35, -880.46, -1716.61, false, 'bezgelor'),
  (156, 0, 24368, 14, 22, 1229, -2676.81, -880.46, -1718.6, false, 'bezgelor'),
  (156, 1, 24367, 14, 22, 1229, -2654.47, -880.46, -1744.96, false, 'bezgelor'),
  (156, 1, 24368, 14, 22, 1229, -2649.35, -880.46, -1716.61, false, 'bezgelor'),
  (156, 1, 24368, 14, 22, 1229, -2681.83, -880.46, -1741.97, false, 'bezgelor'),
  (156, 2, 24367, 14, 22, 1229, -2654.47, -880.46, -1744.96, false, 'bezgelor'),
  (156, 2, 24367, 14, 22, 1229, -2649.35, -880.46, -1716.61, false, 'bezgelor'),
  (156, 2, 24368, 14, 22, 1229, -2676.81, -880.46, -1718.6, false, 'bezgelor'),
  (156, 2, 24368, 14, 22, 1229, -2681.83, -880.46, -1741.97, false, 'bezgelor'),
  (156, 3, 24368, 14, 22, 1229, -2654.47, -880.46, -1744.96, false, 'bezgelor'),
  (156, 3, 24367, 14, 22, 1229, -2649.35, -880.46, -1716.61, false, 'bezgelor'),
  (156, 3, 24369, 14, 22, 1229, -2681.83, -880.46, -1741.97, true, 'bezgelor'),
  (300, 0, 30960, 21, 22, 2005, -1817.7, -1251.5, -734.8, false, 'server_choice'),
  (300, 1, 30960, 21, 22, 2005, -1817.7, -1251.5, -734.8, false, 'server_choice'),
  (300, 1, 30960, 21, 22, 2005, -1823.7, -1251.5, -734.8, false, 'server_choice'),
  (300, 2, 30954, 21, 22, 2005, -1820.7, -1251.61, -731.8, true, 'server_choice'),
  (304, 0, 31969, 22, 22, 1548, -2508.5, -938.72, -527.8, false, 'server_choice'),
  (304, 0, 31970, 22, 22, 1548, -2511.5, -938.72, -530.8, false, 'server_choice'),
  (304, 0, 31970, 22, 22, 1548, -2509.4, -938.67, -525.7, false, 'server_choice'),
  (304, 0, 31970, 22, 22, 1548, -2513.6, -938.72, -529.9, false, 'server_choice'),
  (304, 1, 31969, 22, 22, 1548, -2508.5, -938.72, -527.8, false, 'server_choice'),
  (304, 1, 31970, 22, 22, 1548, -2511.5, -938.72, -530.8, false, 'server_choice'),
  (304, 1, 31970, 22, 22, 1548, -2509.4, -938.67, -525.7, false, 'server_choice'),
  (304, 1, 31970, 22, 22, 1548, -2513.6, -938.72, -529.9, false, 'server_choice'),
  (304, 2, 31878, 22, 22, 1548, -2508.5, -938.72, -527.8, true, 'server_choice'),
  (304, 2, 31969, 22, 22, 1548, -2514.5, -938.71, -527.8, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (254, 28632, 5000, 'each_defended', 'server_choice');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (254, 1, 28636, 18, 22, 43, -1766.9, -955.54, -1277.4, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (254, 0, 28640, 19, 22, 43, -1790, -956.22, -1276, false, 'server_choice'),
  (254, 1, 28642, 19, 22, 43, -1787, -956.22, -1279, false, 'server_choice'),
  (254, 2, 28642, 19, 22, 43, -1790, -956.22, -1276, false, 'server_choice'),
  (254, 3, 28641, 19, 22, 43, -1790, -956.22, -1276, false, 'server_choice');
