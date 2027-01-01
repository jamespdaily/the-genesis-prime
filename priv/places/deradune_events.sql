-- Deradune's Soldier holdout events (World 22): quests 5501 (PathSoldierEvent 148), 5511
-- (153) and 5905 (184). An event starts at the press of its starter, which stands from the
-- world data: Creature2 23785, 23991 and 26280. The client's rows give an event's times and
-- wave indexes; these rows give the starter, the pause after a dead wave and who attacks in
-- each wave.
--
-- 5501 (`bezgelor`): the creatures, the 3 s pause and the order of the points are bezgelor
-- 35b068943's record of a retail recording. The points are WorldLocation2 17534 and 17532.
--
-- 5511 and 5905 (`server_choice`): the creatures are the ones whose Creature2 description
-- names the quest or its holdout. The wave split, the 5 s pause and the points, 3 m from
-- the starter, are guesses. Heights are the floor the client's files give at the point
-- (`scripts/data/dungeon_scan.py floors`); 5905's starter stands inside an Exo-Lab, so its
-- attackers take the room's floor, not the ground above it.
--
-- A level is the quest's, kept inside the creature's Creature2 range (a guess).
--
-- The attackers of 5905 have Faction2 219 in their Creature2 rows, which the Dominion cannot
-- fight, so each takes Faction2 218, hostile to players (`server_choice`).
--
-- Gap: the delay of 10 s before the first skeleton of the holdout of Deradune's quest 5501 is dropped, so it comes as its wave is announced
-- Gap: the ring on the ground (Creature2 16585) and all spoken lines of Deradune's holdouts are not played
-- Gap: the waves, their points and the pause of the holdouts of Deradune's quests 5511 and 5905 are guesses of this server
-- Gap: a player cannot target the attackers of the holdout of Deradune's quest 5905, since their Creature2 uiFlags have bit 0x4000, so only an attack that needs no target hits them, and that they attack is a guess of this server
-- Gap: the faction of the attackers of the holdout of Deradune's quest 5905 is a guess of this server
-- Gap: no attack of the attackers of the holdout of Deradune's quest 5905 is stored, so they strike with the server's default attack
-- Gap: the levels of the attackers of Deradune's holdouts (quests 5501, 5511 and 5905) are guesses of this server, taken from the quest's level

insert into content.creature_faction (creature_id, faction_id, source)
values (26326, 218, 'server_choice'), (26327, 218, 'server_choice'), (26630, 218, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (148, 23785, 3000, 'bezgelor'),
  (153, 23991, 5000, 'server_choice'),
  (184, 26280, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (148, 0, 23775, 7, 22, 1286, -5514.36, -919.14, -1666.97, false, 'bezgelor'),
  (148, 1, 23775, 7, 22, 1704, -5527.54, -918.45, -1694.44, false, 'bezgelor'),
  (148, 2, 23790, 7, 22, 1704, -5527.54, -918.45, -1694.44, false, 'bezgelor'),
  (153, 0, 50878, 10, 22, 587, -4802.9, -896.59, -1868.2, false, 'server_choice'),
  (153, 0, 50880, 10, 22, 587, -4808.9, -896.57, -1868.2, false, 'server_choice'),
  (153, 1, 50877, 10, 22, 587, -4805.9, -896.59, -1865.2, false, 'server_choice'),
  (153, 1, 50881, 10, 22, 587, -4805.9, -896.59, -1871.2, false, 'server_choice'),
  (153, 2, 50882, 10, 22, 587, -4802.9, -896.59, -1868.2, false, 'server_choice'),
  (184, 0, 26326, 13, 22, 1339, -5099.3, -1220.11, 406.7, false, 'server_choice'),
  (184, 0, 26327, 13, 22, 1339, -5105.3, -1220.11, 406.7, false, 'server_choice'),
  (184, 0, 26630, 13, 22, 1339, -5102.3, -1220.11, 409.7, false, 'server_choice');
