-- Wilderrun's Soldier holdouts (World 22): quests 7763 (PathSoldierEvent 589), 6227 (224),
-- 6271 (234), 6441 (449), 8029 (448), 8075 and 7753 (419) and 7913 (588). An event starts at
-- its starter, which stands from the world data: the Hybridization Console 39072 at its
-- goal's marker (WorldLocation2 31048), the datachrons 47594 and 47595, the Mysterious Stone
-- Heads 27364 and 40734, the Genetic Analysis Probe 39208 and the Leaking Soulrot Canister
-- 58904. A press starts it, except at a stone head, which has no activate spell: a talk with
-- it starts the event (a guess). The client's rows give an event's times and wave indexes;
-- these rows give the starter, the pause after a dead wave and who attacks in each wave.
--
-- 7763 (`server_choice`): the attackers are the three creatures the client's rows describe as
-- `Q7763 Holdout`, each of level 41: the Failed Luminai Prototypes 58984 (a skeleton) and
-- 58985 (a human), and the Luminai Prototype 58986, which comes last. No recording shows the
-- event. How many come, in which wave, the 5 s pause and the points are guesses. The points
-- lie 10 from the console, inside the area where the retail record saw the prototypes.
--
-- 6227 and 6271 (`bezgelor`): the creatures, waves, points and 9 s pause are bezgelor's record
-- of one recording of each: Torine Fastpaw 27527, then the Torine Sister 27919 or 29863, which
-- the client describes as the holdout's boss. The points are WorldLocation2 21058 and 21059,
-- then 21459 and 21458.
--
-- 6441 and 8029 (`server_choice`): the Wildbranch Rageclaw 27466 and Clipclaw 27674, which the
-- retail record saw within 15 of both heads, then the Wildbranch Screamer 29119.
--
-- 8075 and 7753 (`server_choice`): the four creatures the client describes as `Q7753 Holdout`
-- (TargetGroup 6779): 39204, 48385, 39205 and the boss 39206. The retail record saw all of
-- them within 45 of the probe.
--
-- 7913 (`server_choice`): the five Soulrot Slaves the client describes as `Q7913`: 58893,
-- 58894, 58896, 58897 and 58898. The retail record saw all of them within 30 of the canister.
--
-- For 6441, 8029, 8075, 7753 and 7913 how many come, in which wave, the points and the 5 s
-- pause are guesses. Heights are the floor the client's files give at the point
-- (`scripts/data/dungeon_scan.py floors`), but for 7913: the world database has the canister
-- and two units beside it at -572.07 to -572.23, and the files give only the ground under
-- them there, so its height is a guess. A level is the quest's, kept inside the creature's
-- Creature2 range (a guess).
--
-- Gap: the counts, the order, the points and the pause of the holdout of Wilderrun's quest 7763 are guesses of this server
-- Gap: the counts, the order, the points and the pause of the holdouts of Wilderrun's quests 6441, 7753, 7913, 8029 and 8075 are guesses of this server
-- Gap: the height of the attackers of the holdout of Wilderrun's quest 7913 is a guess of this server
-- Gap: that a Wildbranch Screamer comes for the Dominion in the holdout of Wilderrun's quest 8029 is a guess of this server, copied from the Exile quest 6441
-- Gap: the Wildbranch Screamer of the holdouts of Wilderrun's quests 6441 and 8029 calls no razortails, though the client calls it a summoner and the retail record saw Summoned Razortails at both heads
-- Gap: that a talk with the stone head starts the holdouts of Wilderrun's quests 6441 and 8029 is a guess of this server
-- Gap: Dorian Walker and Artemis Zin do not come or speak at the win of the holdouts of Wilderrun's quests 6227 and 6271
-- Gap: the levels of the attackers of the holdouts of Wilderrun's quests 6227, 6271, 6441, 7753, 7913, 8029 and 8075 are guesses of this server, taken from the quest's level
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of Wilderrun's holdouts are not played
-- Gap: the stored creatures near the starters of the holdouts of Wilderrun's quests 6227, 6271 and 8029 may join the fight, and count for no wave

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (589, 39072, 5000, 'server_choice'),
  (224, 47594, 9000, 'bezgelor'),
  (234, 47595, 9000, 'bezgelor'),
  (449, 27364, 5000, 'server_choice'),
  (448, 40734, 5000, 'server_choice'),
  (419, 39208, 5000, 'server_choice'),
  (588, 58904, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (589, 0, 58984, 41, 22, 2183, 1632.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 0, 58984, 41, 22, 2183, 1646.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 0, 58985, 41, 22, 2183, 1639.7, -995.6, -3909.7, false, 'server_choice'),
  (589, 1, 58984, 41, 22, 2183, 1630.0, -995.5, -3919.7, false, 'server_choice'),
  (589, 1, 58984, 41, 22, 2183, 1649.5, -995.54, -3919.7, false, 'server_choice'),
  (589, 1, 58985, 41, 22, 2183, 1632.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 1, 58985, 41, 22, 2183, 1646.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 2, 58986, 41, 22, 2183, 1639.7, -995.6, -3909.7, true, 'server_choice'),
  (224, 0, 27527, 35, 22, 1485, 2467.3, -773.62, -2445.9, false, 'bezgelor'),
  (224, 1, 27527, 35, 22, 1485, 2467.3, -773.62, -2445.9, false, 'bezgelor'),
  (224, 2, 27527, 35, 22, 1485, 2490.5, -771.04, -2489.9, false, 'bezgelor'),
  (224, 3, 27919, 35, 22, 1485, 2490.5, -771.04, -2489.9, true, 'bezgelor'),
  (234, 0, 27527, 36, 22, 1408, 1364.7, -783.70, -2657.5, false, 'bezgelor'),
  (234, 1, 27527, 36, 22, 1408, 1374.9, -782.95, -2650.7, false, 'bezgelor'),
  (234, 2, 27527, 36, 22, 1408, 1364.7, -783.70, -2657.5, false, 'bezgelor'),
  (234, 3, 29863, 35, 22, 1408, 1374.9, -782.95, -2650.7, true, 'bezgelor'),
  (449, 1, 27466, 35, 22, 1485, 2302, -749.96, -2230, false, 'server_choice'),
  (449, 1, 27466, 35, 22, 1485, 2293, -751.02, -2240, false, 'server_choice'),
  (449, 1, 27466, 35, 22, 1485, 2302, -750.59, -2250, false, 'server_choice'),
  (449, 2, 27466, 35, 22, 1485, 2302, -749.96, -2230, false, 'server_choice'),
  (449, 2, 27466, 35, 22, 1485, 2293, -751.02, -2240, false, 'server_choice'),
  (449, 2, 27674, 35, 22, 1485, 2302, -750.59, -2250, false, 'server_choice'),
  (449, 3, 27466, 35, 22, 1485, 2302, -749.96, -2230, false, 'server_choice'),
  (449, 3, 27466, 35, 22, 1485, 2293, -751.02, -2240, false, 'server_choice'),
  (449, 3, 27674, 35, 22, 1485, 2302, -750.59, -2250, false, 'server_choice'),
  (449, 4, 29119, 35, 22, 1485, 2302, -749.96, -2230, true, 'server_choice'),
  (448, 4, 27466, 35, 22, 1534, 1213, -752.65, -2394, false, 'server_choice'),
  (448, 4, 27466, 35, 22, 1534, 1203, -752.71, -2404, false, 'server_choice'),
  (448, 4, 27466, 35, 22, 1534, 1213, -754.27, -2414, false, 'server_choice'),
  (448, 5, 27466, 35, 22, 1534, 1213, -752.65, -2394, false, 'server_choice'),
  (448, 5, 27466, 35, 22, 1534, 1203, -752.71, -2404, false, 'server_choice'),
  (448, 5, 27674, 35, 22, 1534, 1213, -754.27, -2414, false, 'server_choice'),
  (448, 6, 27466, 35, 22, 1534, 1213, -752.65, -2394, false, 'server_choice'),
  (448, 6, 27466, 35, 22, 1534, 1203, -752.71, -2404, false, 'server_choice'),
  (448, 6, 27674, 35, 22, 1534, 1213, -754.27, -2414, false, 'server_choice'),
  (448, 7, 29119, 35, 22, 1534, 1213, -752.65, -2394, true, 'server_choice'),
  (419, 0, 39204, 39, 22, 2073, 2186.7, -776.75, -4440, false, 'server_choice'),
  (419, 0, 48385, 39, 22, 2073, 2166.7, -776.50, -4440, false, 'server_choice'),
  (419, 1, 48385, 39, 22, 2073, 2186.7, -776.75, -4440, false, 'server_choice'),
  (419, 1, 39204, 39, 22, 2073, 2166.7, -776.50, -4440, false, 'server_choice'),
  (419, 2, 39205, 39, 22, 2073, 2186.7, -776.75, -4440, false, 'server_choice'),
  (419, 2, 39205, 39, 22, 2073, 2166.7, -776.50, -4440, false, 'server_choice'),
  (419, 3, 39206, 39, 22, 2073, 2186.7, -776.75, -4440, true, 'server_choice'),
  (588, 1, 58893, 38, 22, 2071, 3524, -572.2, -4228, false, 'server_choice'),
  (588, 1, 58896, 38, 22, 2071, 3514, -572.2, -4228, false, 'server_choice'),
  (588, 1, 58898, 38, 22, 2071, 3514, -572.2, -4222, false, 'server_choice'),
  (588, 2, 58893, 38, 22, 2071, 3524, -572.2, -4228, false, 'server_choice'),
  (588, 2, 58896, 38, 22, 2071, 3514, -572.2, -4228, false, 'server_choice'),
  (588, 2, 58894, 38, 22, 2071, 3514, -572.2, -4222, false, 'server_choice'),
  (588, 3, 58896, 38, 22, 2071, 3524, -572.2, -4228, false, 'server_choice'),
  (588, 3, 58898, 38, 22, 2071, 3514, -572.2, -4228, false, 'server_choice'),
  (588, 3, 58897, 38, 22, 2071, 3514, -572.2, -4222, false, 'server_choice'),
  (588, 4, 58894, 38, 22, 2071, 3524, -572.2, -4228, false, 'server_choice'),
  (588, 4, 58897, 38, 22, 2071, 3514, -572.2, -4228, false, 'server_choice');
