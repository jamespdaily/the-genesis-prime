-- Grimvault's Soldier holdout events (World 1061): quests 7681 (PathSoldierEvent 397), 7670
-- (422), 8095 (445), 8047 and 7967 (450), 8127 (451), 8945 (556) and 8954 (557). An event
-- starts at the press of its starter: Creature2 39350, 40945, 40911, 50305 and 50591 stand
-- from the world data, and the Luring Flares 38200 and 40389 from the place file
-- `crashed_ships`. The client's rows give an event's times and wave indexes; these rows give
-- the starter, the pause after a dead wave and who attacks in each wave.
--
-- 8095 and 7681 (`bezgelor`): the creatures, their points and the pause are bezgelor's record
-- of two retail recordings. bezgelor puts a whole wave at one point; the 3 between its
-- attackers is a guess of this server. The last wave is a guess against that record
-- (`retail_record`): the recordings, as bezgelor reads them, show the Starblight Desolator
-- (46473), and the Starblight Triturator (46470) comes here. Both are in the quest's
-- TargetGroup 7124. The retail record holds 180 sightings of the Triturator, all within 30 of
-- a flare, and no page of the Desolator, whose client difficulty is 9, for a group of five.
--
-- 8127 (`bezgelor`): the creatures, their points and the pause are bezgelor's record of a
-- retail recording; bezgelor marks the 3 between the attackers as its choice.
--
-- 7670 (`bezgelor_guess`): the creatures, their levels and the shape of 8127, at the
-- Dominion's pod. No recording and no retail sighting shows who attacks there: the retail
-- record saw Eyeblight Corruptors only at the Exile's pod.
--
-- 8047 and 7967 (`retail_record`): one Skeletal Gorganoth, which the client names the holdout
-- of Grimvault Tract 1.2, the tract of the pylon. Its 78 retail sightings lie within 44 of the
-- pylon, and the point is their middle.
--
-- 8945 and 8954 (`server_choice`): the attackers are the three names the retail record saw
-- only at these two soldiers in Western Grimvault. How many come, when, the 5 s pause and the
-- points 3 from the soldier are guesses.
--
-- Heights are the floor the client's files give at the point (`scripts/data/dungeon_scan.py
-- floors`): in the ships the entry deck, not the hold under it, and at 8954 the ground, not
-- the Strain spire above it. A level is the quest's, kept inside the creature's Creature2
-- range (a guess).
--
-- Gap: a Starblight Triturator comes in the last wave of the holdouts of Grimvault's quests 7681 and 8095, though two recordings show a Starblight Desolator there, which is made for five players
-- Gap: which point each wave of the holdout of Grimvault's quest 7681 comes from is a guess of this server, copied from the other ship
-- Gap: the points 3 apart of the attackers in one wave of the holdouts of Grimvault's quests 7681, 8095 and 8127 are guesses
-- Gap: the attackers, their points and the pause of the holdout of Grimvault's quest 7670 are a guess, copied from the Exile quest 8127
-- Gap: all attackers of the holdout of Grimvault's quest 8127 are level 46, though a recording shows its Corruptors at level 50 and the others at 45 and 46
-- Gap: that one Skeletal Gorganoth comes in the holdout of Grimvault's quests 7967 and 8047, and where it comes, is a guess from where it was seen, as no recording shows it
-- Gap: the counts, the order, the points and the pause of the holdouts of Grimvault's quests 8945 and 8954 are guesses of this server
-- Gap: the attackers of the holdouts of Grimvault's quests 8945 and 8954 are hostile to the soldier too, and they do not attack him
-- Gap: the lines of the people in the cryo pods, the bursts of light as the probes arrive, the ring on the ground (Creature2 16585) and all other spoken lines of Grimvault's holdouts are not played
-- Gap: the levels of the attackers of Grimvault's holdouts are guesses of this server, taken from the quest's level
--
-- Quests 8574 (PathSoldierEvent 485, 487, 488 and 489) and 8984 (561 to 564) are Defend
-- events, each started at a Turret Repair Point, which stands from the world data. Each
-- defends three Eldan Repair Constructs (42936), and both attackers of a wave go for the
-- same one (`one_defended`). Event 489 (`bezgelor`) is bezgelor's record of a recording of
-- 2017: its creatures, waves, points and 9 s pause. The others copy it, with bezgelor's guess
-- of their waves (`bezgelor_guess`). The constructs' places are bezgelor's. Where two
-- attackers come from one point, the second stands 3 beside the first (a guess).
--
-- Gap: the waves of the Defend events 485, 487 and 488 of Grimvault's quest 8574 and of the four of quest 8984 are bezgelor's guess after event 489
-- Gap: in the Defend events of Grimvault's quests 8574 and 8984 the constructs keep their wounds after a dead wave, though the recording of event 489 shows them whole again 1.75 s after it
-- Gap: the two attackers of a wave of event 489 of Grimvault's quest 8574 come from one point in the recording, and here they stand 3 apart, a guess
-- Gap: the levels of the creatures of the Defend events of Grimvault's quests 8574 and 8984 are guesses of this server
-- Gap: the ring on the ground (Creature2 16585), the repair beams and the spoken lines of the Defend events of Grimvault's quests 8574 and 8984 are not played

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (397, 38200, 7000, 'bezgelor'),
  (422, 39350, 8800, 'bezgelor_guess'),
  (445, 40389, 7000, 'bezgelor'),
  (450, 40911, 5000, 'retail_record'),
  (451, 40945, 8800, 'bezgelor'),
  (556, 50305, 5000, 'server_choice'),
  (557, 50591, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (397, 0, 46443, 48, 1061, 2081, 1495.6, -1530.79, -4241.7, false, 'bezgelor'),
  (397, 0, 46443, 48, 1061, 2081, 1498.6, -1530.79, -4241.7, false, 'bezgelor'),
  (397, 0, 46443, 48, 1061, 2081, 1501.6, -1530.79, -4241.7, false, 'bezgelor'),
  (397, 0, 46443, 48, 1061, 2081, 1498.6, -1530.79, -4244.7, false, 'bezgelor'),
  (397, 1, 46454, 48, 1061, 2081, 1495.8, -1530.79, -4281.7, false, 'bezgelor'),
  (397, 1, 46454, 48, 1061, 2081, 1498.8, -1530.79, -4281.7, false, 'bezgelor'),
  (397, 1, 46454, 48, 1061, 2081, 1501.8, -1530.79, -4281.7, false, 'bezgelor'),
  (397, 2, 46470, 48, 1061, 2081, 1491.8, -1530.79, -4248.4, true, 'retail_record'),
  (445, 0, 46443, 48, 1061, 2309, 1995.2, -1530.79, -4246.1, false, 'bezgelor'),
  (445, 0, 46443, 48, 1061, 2309, 1998.2, -1530.79, -4246.1, false, 'bezgelor'),
  (445, 0, 46443, 48, 1061, 2309, 2001.2, -1530.38, -4246.1, false, 'bezgelor'),
  (445, 0, 46443, 48, 1061, 2309, 1998.2, -1530.36, -4249.1, false, 'bezgelor'),
  (445, 1, 46454, 48, 1061, 2309, 1995.2, -1530.79, -4279.9, false, 'bezgelor'),
  (445, 1, 46454, 48, 1061, 2309, 1998.2, -1530.79, -4279.9, false, 'bezgelor'),
  (445, 1, 46454, 48, 1061, 2309, 2001.2, -1530.64, -4279.9, false, 'bezgelor'),
  (445, 2, 46470, 48, 1061, 2309, 1989.1, -1530.79, -4253.5, true, 'retail_record'),
  (422, 0, 38295, 46, 1061, 2118, 2340.3, -921.71, 550.7, false, 'bezgelor_guess'),
  (422, 0, 38295, 46, 1061, 2118, 2342.4, -922.52, 548.6, false, 'bezgelor_guess'),
  (422, 0, 38297, 46, 1061, 2118, 2338.2, -920.74, 552.8, false, 'bezgelor_guess'),
  (422, 1, 38295, 46, 1061, 2118, 2338.3, -918.22, 573.5, false, 'bezgelor_guess'),
  (422, 1, 38295, 46, 1061, 2118, 2340.4, -918.7, 575.6, false, 'bezgelor_guess'),
  (422, 1, 38297, 46, 1061, 2118, 2336.2, -917.8, 571.4, false, 'bezgelor_guess'),
  (422, 1, 38297, 46, 1061, 2118, 2342.5, -918.98, 577.7, false, 'bezgelor_guess'),
  (422, 2, 46576, 46, 1061, 2118, 2340.3, -921.71, 550.7, false, 'bezgelor_guess'),
  (422, 2, 46576, 46, 1061, 2118, 2359.0, -925.12, 547.4, false, 'bezgelor_guess'),
  (450, 0, 38087, 46, 1061, 2129, 1968.0, -1014.47, -572.0, true, 'retail_record'),
  (451, 0, 38295, 46, 1061, 2175, 1302.8, -963.53, 440.2, false, 'bezgelor'),
  (451, 0, 38295, 46, 1061, 2175, 1304.9, -963.59, 438.1, false, 'bezgelor'),
  (451, 0, 38297, 46, 1061, 2175, 1300.7, -963.53, 442.3, false, 'bezgelor'),
  (451, 1, 38295, 46, 1061, 2175, 1302.5, -964.86, 462.3, false, 'bezgelor'),
  (451, 1, 38295, 46, 1061, 2175, 1304.6, -965.05, 464.4, false, 'bezgelor'),
  (451, 1, 38297, 46, 1061, 2175, 1300.4, -964.63, 460.2, false, 'bezgelor'),
  (451, 1, 38297, 46, 1061, 2175, 1306.7, -965.34, 466.5, false, 'bezgelor'),
  (451, 2, 46576, 46, 1061, 2175, 1302.8, -963.53, 440.2, false, 'bezgelor'),
  (451, 2, 46576, 46, 1061, 2175, 1321.6, -963.98, 439.8, false, 'bezgelor'),
  (556, 0, 38295, 47, 1061, 2752, 1069.8, -995.72, -3419.7, false, 'server_choice'),
  (556, 0, 38295, 47, 1061, 2752, 1063.8, -995.84, -3419.7, false, 'server_choice'),
  (556, 0, 38295, 47, 1061, 2752, 1066.8, -995.83, -3416.7, false, 'server_choice'),
  (556, 1, 38295, 47, 1061, 2752, 1069.8, -995.72, -3419.7, false, 'server_choice'),
  (556, 1, 38295, 47, 1061, 2752, 1063.8, -995.84, -3419.7, false, 'server_choice'),
  (556, 1, 38987, 46, 1061, 2752, 1066.8, -995.83, -3416.7, false, 'server_choice'),
  (556, 2, 48148, 47, 1061, 2752, 1069.8, -995.72, -3419.7, false, 'server_choice'),
  (556, 2, 38987, 46, 1061, 2752, 1063.8, -995.84, -3419.7, false, 'server_choice'),
  (557, 0, 38295, 47, 1061, 2752, 226.7, -956.65, -3572.4, false, 'server_choice'),
  (557, 0, 38295, 47, 1061, 2752, 220.7, -955.74, -3572.4, false, 'server_choice'),
  (557, 0, 38295, 47, 1061, 2752, 223.7, -956.74, -3569.4, false, 'server_choice'),
  (557, 1, 38295, 47, 1061, 2752, 226.7, -956.65, -3572.4, false, 'server_choice'),
  (557, 1, 38295, 47, 1061, 2752, 220.7, -955.74, -3572.4, false, 'server_choice'),
  (557, 1, 38987, 46, 1061, 2752, 223.7, -956.74, -3569.4, false, 'server_choice'),
  (557, 2, 48148, 47, 1061, 2752, 226.7, -956.65, -3572.4, false, 'server_choice'),
  (557, 2, 38987, 46, 1061, 2752, 220.7, -955.74, -3572.4, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (485, 42933, 9000, 'one_defended', 'bezgelor_guess'),
  (487, 42937, 9000, 'one_defended', 'bezgelor_guess'),
  (488, 42938, 9000, 'one_defended', 'bezgelor_guess'),
  (489, 42939, 9000, 'one_defended', 'bezgelor'),
  (561, 59236, 9000, 'one_defended', 'bezgelor_guess'),
  (562, 59237, 9000, 'one_defended', 'bezgelor_guess'),
  (563, 59238, 9000, 'one_defended', 'bezgelor_guess'),
  (564, 59240, 9000, 'one_defended', 'bezgelor_guess');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source)
values
  (485, 1, 42936, 47, 1061, 4243, -567.11, -952.47, -3459.77, 'bezgelor'),
  (485, 2, 42936, 47, 1061, 4243, -576.34, -952.87, -3454.95, 'bezgelor'),
  (485, 3, 42936, 47, 1061, 4243, -572.09, -952.83, -3468.85, 'bezgelor'),
  (487, 1, 42936, 47, 1061, 4243, -644.82, -952.43, -3594.8, 'bezgelor'),
  (487, 2, 42936, 47, 1061, 4243, -639.56, -952.83, -3585.67, 'bezgelor'),
  (487, 3, 42936, 47, 1061, 4243, -654.41, -952.8, -3589.99, 'bezgelor'),
  (488, 1, 42936, 47, 1061, 4248, -779.81, -952.39, -3517.6, 'bezgelor'),
  (488, 2, 42936, 47, 1061, 4248, -770.73, -952.8, -3522.76, 'bezgelor'),
  (488, 3, 42936, 47, 1061, 4248, -775.0, -952.76, -3508.36, 'bezgelor'),
  (489, 1, 42936, 47, 1061, 4248, -702.43, -952.51, -3382.18, 'bezgelor'),
  (489, 2, 42936, 47, 1061, 4248, -707.77, -952.91, -3391.69, 'bezgelor'),
  (489, 3, 42936, 47, 1061, 4248, -692.68, -952.87, -3387.52, 'bezgelor'),
  (561, 1, 42936, 47, 1061, 4244, -645.75, -952.39, -4597.74, 'bezgelor'),
  (561, 2, 42936, 47, 1061, 4244, -654.71, -952.8, -4602.91, 'bezgelor'),
  (561, 3, 42936, 47, 1061, 4244, -640.28, -952.76, -4606.46, 'bezgelor'),
  (562, 1, 42936, 47, 1061, 4244, -567.75, -952.51, -4732.17, 'bezgelor'),
  (562, 2, 42936, 47, 1061, 4244, -572.63, -952.91, -4723.23, 'bezgelor'),
  (562, 3, 42936, 47, 1061, 4244, -576.55, -952.87, -4737.56, 'bezgelor'),
  (563, 1, 42936, 47, 1061, 4245, -701.96, -952.47, -4810.36, 'bezgelor'),
  (563, 2, 42936, 47, 1061, 4245, -692.94, -952.87, -4805.08, 'bezgelor'),
  (563, 3, 42936, 47, 1061, 4245, -707.49, -952.84, -4801.46, 'bezgelor'),
  (564, 1, 42936, 47, 1061, 4245, -780.08, -952.43, -4675.7, 'bezgelor'),
  (564, 2, 42936, 47, 1061, 4245, -774.91, -952.84, -4684.83, 'bezgelor'),
  (564, 3, 42936, 47, 1061, 4245, -771.21, -952.8, -4670.13, 'bezgelor');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (485, 0, 51527, 48, 1061, 4243, -584.88, -952.87, -3443.01, false, 'bezgelor_guess'),
  (485, 0, 51527, 48, 1061, 4243, -581.88, -952.87, -3443.01, false, 'bezgelor_guess'),
  (487, 0, 51529, 48, 1061, 4243, -626.78, -952.83, -3576.44, false, 'bezgelor_guess'),
  (487, 0, 51529, 48, 1061, 4243, -623.78, -952.83, -3576.44, false, 'bezgelor_guess'),
  (488, 0, 51527, 48, 1061, 4248, -761.88, -952.8, -3534.99, false, 'bezgelor_guess'),
  (488, 0, 51527, 48, 1061, 4248, -758.88, -952.8, -3534.99, false, 'bezgelor_guess'),
  (488, 1, 51528, 48, 1061, 4248, -793.63, -952.39, -3521.3, false, 'bezgelor_guess'),
  (488, 1, 51529, 48, 1061, 4248, -790.63, -952.39, -3521.3, false, 'bezgelor_guess'),
  (489, 0, 51528, 48, 1061, 4248, -683.86, -952.87, -3370.93, false, 'bezgelor'),
  (489, 0, 51528, 48, 1061, 4248, -680.86, -952.87, -3370.93, false, 'bezgelor'),
  (489, 1, 51527, 48, 1061, 4248, -683.86, -952.87, -3370.93, false, 'bezgelor'),
  (489, 1, 51527, 48, 1061, 4248, -680.86, -952.87, -3370.93, false, 'bezgelor'),
  (561, 0, 51528, 48, 1061, 4244, -665.46, -952.8, -4603.73, false, 'bezgelor_guess'),
  (561, 0, 51528, 48, 1061, 4244, -662.46, -952.8, -4603.73, false, 'bezgelor_guess'),
  (562, 0, 51529, 48, 1061, 4244, -574.55, -952.91, -4713.96, false, 'bezgelor_guess'),
  (562, 0, 51529, 48, 1061, 4244, -571.55, -952.91, -4713.96, false, 'bezgelor_guess'),
  (563, 1, 51527, 48, 1061, 4245, -680.4, -952.87, -4804.59, false, 'bezgelor_guess'),
  (563, 1, 51527, 48, 1061, 4245, -677.4, -952.87, -4804.59, false, 'bezgelor_guess'),
  (563, 2, 51528, 48, 1061, 4245, -687.43, -952.87, -4818.04, false, 'bezgelor_guess'),
  (563, 2, 51529, 48, 1061, 4245, -684.43, -952.87, -4818.04, false, 'bezgelor_guess'),
  (564, 1, 51528, 48, 1061, 4245, -773.89, -952.84, -4696.57, false, 'bezgelor_guess'),
  (564, 1, 51528, 48, 1061, 4245, -770.89, -952.84, -4696.57, false, 'bezgelor_guess'),
  (564, 2, 51527, 48, 1061, 4245, -789.55, -952.84, -4692.31, false, 'bezgelor_guess'),
  (564, 2, 51527, 48, 1061, 4245, -786.55, -952.84, -4692.31, false, 'bezgelor_guess');
