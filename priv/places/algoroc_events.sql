-- Algoroc's Soldier holdout events (World 51): 4023's (PathSoldierEvent 92), 4853's two (97
-- and 98) and 4978's (99). An event starts at the press of its starter, which stands from
-- the world data: Creature2 17748, 18341, 18342 and 20727. The client's rows give an event's
-- times and wave indexes; these rows give the starter, the 5 s pause after a dead wave and
-- who attacks in each wave.
--
-- 4023 and 4853 (`bezgelor`): the waves' creatures, their points and the pause are bezgelor
-- 35b068943's designed_quest_holdouts.json, from retail recordings of the two quests. bezgelor
-- holds a delay for single attackers, which is dropped: a wave comes whole.
--
-- 4978 (`server_choice`): no recording shows it. Its wave split (three, then three, then the
-- boss), its pause and its points, 3 m from the starter, are guesses of this server.
--
-- Heights are the floor the client's files give at the point (`scripts/data/dungeon_scan.py
-- floors`). At 4023's southeast point the files give two: the ground (-1054.44) and the top
-- of a prop above it (-1049.62); the ground is taken. A level is the quest's, kept inside the
-- creature's Creature2 range (a guess): 9 for 4023, 13 and 14 for 4853, 12 for 4978.
--
-- Gap: bezgelor's delays for single attackers of Algoroc's holdouts are dropped, so the last wave of quest 4023 and of both holdouts of quest 4853 comes 5 s after it is announced
-- Gap: the waves, their points and the pause of the holdout of Algoroc's quest 4978 are guesses of this server
-- Gap: the levels of the attackers of Algoroc's holdouts (quests 4023, 4853 and 4978) are guesses of this server, taken from the quest's level

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (92, 17748, 5000, 'bezgelor'),
  (97, 18341, 5000, 'bezgelor'),
  (98, 18342, 5000, 'bezgelor'),
  (99, 20727, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (92, 1, 17974, 9, 51, 21, 4049.5, -1053.67, -3961.0, false, 'bezgelor'),
  (92, 1, 17974, 9, 51, 21, 4054.6, -1054.87, -3889.0, false, 'bezgelor'),
  (92, 1, 17975, 9, 51, 21, 4086.6, -1054.44, -3911.0, false, 'bezgelor'),
  (92, 2, 17977, 9, 51, 21, 4049.5, -1053.67, -3961.0, false, 'bezgelor'),
  (92, 2, 17974, 9, 51, 21, 4054.6, -1054.87, -3889.0, false, 'bezgelor'),
  (92, 2, 17974, 9, 51, 21, 4029.6, -1054.78, -3911.0, false, 'bezgelor'),
  (92, 3, 17976, 9, 51, 21, 4049.5, -1053.67, -3961.0, false, 'bezgelor'),
  (92, 3, 17974, 9, 51, 21, 4054.6, -1054.87, -3889.0, false, 'bezgelor'),
  (92, 3, 17974, 9, 51, 21, 4086.6, -1054.44, -3911.0, false, 'bezgelor'),
  (97, 0, 23993, 13, 51, 786, 4935.0, -1222.6, -4266.0, false, 'bezgelor'),
  (97, 0, 22290, 13, 51, 786, 4931.8, -1222.1, -4271.5, false, 'bezgelor'),
  (97, 0, 22290, 13, 51, 786, 4935.0, -1222.4, -4268.6, false, 'bezgelor'),
  (97, 1, 22293, 14, 51, 786, 4931.0, -1222.6, -4267.0, false, 'bezgelor'),
  (98, 0, 23993, 13, 51, 786, 4927.0, -1222.1, -4181.0, false, 'bezgelor'),
  (98, 0, 22290, 13, 51, 786, 4922.0, -1221.9, -4178.5, false, 'bezgelor'),
  (98, 0, 22290, 13, 51, 786, 4925.0, -1221.6, -4175.5, false, 'bezgelor'),
  (98, 1, 22293, 14, 51, 786, 4927.0, -1222.4, -4183.5, false, 'bezgelor'),
  (99, 0, 20971, 12, 51, 1886, 4357.5, -1076.6, -3725.2, false, 'server_choice'),
  (99, 0, 20971, 12, 51, 1886, 4351.5, -1076.6, -3725.2, false, 'server_choice'),
  (99, 0, 20971, 12, 51, 1886, 4354.5, -1076.6, -3722.2, false, 'server_choice'),
  (99, 1, 20973, 12, 51, 1886, 4354.5, -1076.6, -3728.2, false, 'server_choice'),
  (99, 1, 20971, 12, 51, 1886, 4357.5, -1076.6, -3725.2, false, 'server_choice'),
  (99, 1, 20971, 12, 51, 1886, 4351.5, -1076.6, -3725.2, false, 'server_choice'),
  (99, 2, 30137, 12, 51, 1886, 4354.5, -1076.6, -3722.2, true, 'server_choice');
