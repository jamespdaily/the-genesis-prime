-- Outpost M-13: the client's expedition of PublicEvent 108, World 1319. A row marked
-- `bezgelor` or `bezgelor_guess` is from bezgelor 35b068943; some `bezgelor` stands have a
-- facing that bezgelor calls a guess.
--
-- Left out: goals 4701, 4697 and 4700, which are not run; and the two stands of Creature2 34156,
-- which claim the two parked ships (props 1050346 and 1250626) only for cinematics the server
-- lacks, and the ships are drawn without them.
--
-- Gap: Outpost M-13's marauders steal nothing, and its goal to stop the theft (252) is not run
-- Gap: no asteroid falls in Outpost M-13, no embryo wakes at a dead miner or stands in the hall, and a broken Hive Pod frees nobody
-- Gap: Outpost M-13 has no space helmet, low gravity or cinematic, and its two parked ships are claimed by no unit
-- Gap: Outpost M-13's Exit Panel moves the player who uses it and not the group
-- Gap: Outpost M-13's Exit Panel is closed once its event is over, so a player still on the ship then leaves by a recall
-- Gap: a player of level 50 is not scaled down in Outpost M-13
-- Gap: the Hive Queen of Outpost M-13 has the creature formula's health, where a retail record gives 10,489
-- Gap: 3 of the 7 special abilities of Outpost M-13's two bosses are left out: Spell4 49350, 53868 and 53424
-- Gap: one player who stands still elsewhere holds up Outpost M-13's goal of the cargo hold for the whole group
-- Gap: that 12 marauders stand in Outpost M-13's cargo hold, and where, is read from retail sightings, a guess

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 41201, 1319, 1540, 9791.18, -932.67, 5264.28, -1.0297, 0, 0, 28578, 0, 466, 466, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 29428, 1319, 1540, 9787.18, -932.67, 5267.28, -1.1275, 0, 0, 25459, 9731, 466, 466, 0, 0, null, null, false),
  ('retail_record', 0, 29432, 1319, 1540, 9773.0, -932.59, 5263.0, 0.0, 0, 0, 21349, 0, 466, 466, 0, 0, 'http://www.jabbithole.com:80/npcs/steady-traveler-bosun-63', '20161106213123', true),
  ('bezgelor_guess', 0, 29447, 1319, 1540, 9788.18, -932.67, 5260.28, -0.5585, 0, 0, 25459, 9166, 466, 466, 0, 0, null, null, false),
  -- Both doors stand as Creature2 22494, "Expedition Door", at the client's props. The client's own
  -- creature for each (23591 on the bridge, 41224 "Barracks Door" at the gate) has an animation
  -- condition that never passes (Prerequisite 4106, a level below 1), and bezgelor finds that the
  -- client draws such a door shut whatever stand state it is sent. bezgelor makes the change for
  -- the bridge; the gate is this project's change for the same reason.
  ('client', 4, 22494, 1319, 1183, 9782.28, -929.38, 5224.59, -3.1416, 0, 0, 24764, 0, 219, 219, 1057013, 0, null, null, false),
  ('bezgelor', 10, 23470, 1319, 1183, 9687.39, -926.88, 5035.08, 2.9363, 0, 0, 23952, 0, 219, 219, 0, 0, null, null, false),
  -- The gate of the barracks, which stands as the bridge's door does.
  ('client', 4, 22494, 1319, 1184, -332.26, -503.97, 156.84, -3.1416, 0, 0, 24764, 0, 219, 219, 2502137, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9751.25, -942.9, 5116.56, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9752.56, -942.9, 5109.07, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9766.89, -942.9, 5104.0, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9766.0, -942.9, 5107.69, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9768.55, -942.9, 5114.75, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9777.33, -942.9, 5108.62, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9789.18, -942.9, 5113.41, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9803.45, -942.9, 5105.66, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9799.09, -942.9, 5116.56, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9807.66, -942.9, 5111.96, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9766.31, -942.9, 5126.19, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9786.21, -942.9, 5125.65, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9797.27, -942.9, 5124.8, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9771.78, -942.9, 5131.39, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9793.11, -942.9, 5130.64, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9781.27, -942.9, 5118.18, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 23451, 1319, 1541, 9782.31, -942.9, 5123.86, 0.0, 0, 0, 25444, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 0, 23455, 1319, 1541, 9782.0, -942.65, 5129.0, 0.0, 0, 0, 21557, 0, 383, 383, 0, 0, 'http://www.jabbithole.com/npcs/ransacker-rorgh-64', '20170901235617', true),
  ('client', 0, 29468, 1319, 1186, -240.64, -498.69, 17.35, 0.0, 0, 0, 21355, 9028, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29512, 1319, 1184, -330.0, -506.51, 118.0, 0.0, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29578, 1319, 1184, -329.0, -503.52, 151.0, 0.6283, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29579, 1319, 2012, -314.0, -506.51, 90.0, 1.2566, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29581, 1319, 1184, -292.0, -506.51, 137.0, 1.885, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29582, 1319, 2012, -280.0, -506.51, 103.0, 2.5133, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29583, 1319, 2012, -265.0, -496.2, 78.0, 3.1416, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29585, 1319, 2012, -259.0, -506.51, 135.0, 3.7699, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29586, 1319, 2012, -254.0, -498.75, 63.0, 4.3982, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29587, 1319, 2012, -235.0, -498.74, 74.0, 5.0265, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29512, 1319, 2012, -234.0, -503.67, 105.0, 5.6549, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29578, 1319, 2012, -230.0, -503.65, 121.0, 0.0, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29579, 1319, 2012, -224.0, -503.8, 151.0, 0.6283, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29581, 1319, 2012, -214.0, -503.65, 114.0, 1.2566, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29582, 1319, 1186, -211.0, -498.78, 61.0, 1.885, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29583, 1319, 2012, -196.0, -498.78, 85.0, 2.5133, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29585, 1319, 1184, -194.0, -498.57, 18.0, 3.1416, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -223.3, -509.49, -54.3, -3.1416, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -198.5, -523.38, -89.2, -0.7418, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -180.0, -523.23, -102.5, 1.6581, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -146.0, -450.89, -11.0, -2.2253, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -141.0, -459.98, -31.0, 0.1745, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23626, 1319, 1184, -139.0, -499.02, -78.0, 2.5744, 0, 0, 21753, 0, 858, 858, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -352.0, -511.95, 196.0, -3.1416, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -353.0, -511.45, 191.0, -0.7418, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -356.0, -512.95, 197.0, 1.6581, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -196.0, -523.08, -79.0, -2.2253, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -199.0, -523.39, -89.0, 0.1745, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -192.0, -523.02, -91.0, 2.5744, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -198.0, -523.77, -99.0, -1.309, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -378.0, -516.95, 208.0, 1.0908, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 23539, 1319, 1184, -384.0, -517.33, 209.0, -2.7925, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -220.3, -508.76, -52.3, -3.1416, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -225.3, -507.44, -50.8, -0.7418, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -177.0, -522.77, -100.5, 1.6581, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -182.0, -523.14, -99.0, -2.2253, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -148.0, -450.8, -7.5, 2.5744, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -138.0, -459.26, -29.0, -1.309, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -143.0, -458.0, -27.5, 1.0908, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -136.0, -497.7, -76.0, -2.7925, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23539, 1319, 1184, -141.0, -496.59, -74.5, -0.3927, 0, 0, 26363, 0, 859, 859, 0, 0, null, null, false),
  ('bezgelor', 0, 29471, 1319, 1186, -228.0, -498.69, 33.0, -3.1416, 0, 0, 25459, 8467, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29477, 1319, 1186, -234.0, -498.69, 27.0, -0.7418, 0, 0, 25682, 8471, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29469, 1319, 1186, -250.0, -498.69, -3.0, -3.1416, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29470, 1319, 1186, -253.0, -498.69, -3.0, -0.7418, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29469, 1319, 1186, -241.0, -498.69, 16.0, 1.6581, 0, 0, 25459, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 29470, 1319, 1184, -194.0, -498.55, 17.0, -2.2253, 0, 0, 25682, 9024, 466, 466, 0, 0, null, null, false),
  ('bezgelor', 0, 23560, 1319, 1184, -200.0, -499.08, -23.0, -3.1416, 0, 0, 25459, 8758, 843, 843, 0, 0, null, null, false),
  ('bezgelor', 0, 23511, 1319, 1184, -206.0, -499.08, -26.0, -0.7418, 0, 0, 25682, 8757, 843, 843, 0, 0, null, null, false),
  ('bezgelor', 0, 29718, 1319, 1185, -466.58, -504.7, 434.6, 2.426, 0, 0, 25456, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 29718, 1319, 1185, -478.99, -504.79, 437.44, 2.275, 0, 0, 25456, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 29718, 1319, 1185, -479.85, -504.73, 424.88, 2.4829, 0, 0, 25456, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -364.0, -540.69, 383.0, -3.1416, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -361.0, -540.7, 430.0, -0.7418, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -369.0, -540.54, 393.0, 1.6581, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -371.0, -540.09, 409.0, -2.2253, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -361.0, -540.71, 374.0, 0.1745, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -370.0, -540.6, 430.0, 2.5744, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -325.0, -541.92, 401.0, -1.309, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -333.0, -537.94, 359.0, 1.0908, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -371.0, -540.67, 386.0, -2.7925, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -368.0, -540.62, 398.0, -0.3927, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -366.0, -540.69, 438.0, 2.0071, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -338.0, -540.62, 445.0, -1.8762, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -348.0, -540.68, 443.0, 0.5236, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -329.0, -540.86, 411.0, 2.9234, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -377.0, -539.27, 418.0, -0.9599, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -327.0, -541.85, 386.0, 1.4399, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 2, 23514, 1319, 1185, -329.0, -540.88, 423.0, -2.4435, 0, 0, 24873, 0, 514, 514, 0, 0, null, null, false),
  ('bezgelor', 0, 23536, 1319, 1185, -331.9, -537.95, 360.73, -1.7989, 0, 0, 25456, 0, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -363.64, -540.74, 399.48, 2.2506, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -365.64, -540.64, 401.48, -3.0358, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -367.64, -540.56, 399.48, 1.5579, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -365.64, -540.6, 397.48, 2.3541, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23536, 1319, 1185, -367.74, -540.67, 432.48, 2.4061, 0, 0, 25456, 0, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -330.2, -541.57, 403.84, -0.9386, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -332.2, -541.23, 405.84, -1.8239, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -334.2, -541.14, 403.84, -0.9175, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -332.2, -541.39, 401.84, -1.6746, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -349.93, -540.56, 356.28, 2.0084, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -351.93, -540.49, 358.28, 2.1717, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -353.93, -539.96, 356.28, 0.3878, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor', 0, 23500, 1319, 1185, -351.93, -540.6, 354.28, 2.0275, 0, 0, 24874, 9753, 513, 513, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 23513, 1319, 1185, -351.43, -540.76, 431.76, 3.1416, 0, 0, 25476, 0, 245, 245, 0, 0, null, null, false),
  ('client', 0, 23532, 1319, 1184, -402.38, -487.7, 117.48, 0.0, 0, 0, 28578, 0, 466, 466, 0, 0, null, null, false),
  ('bezgelor_guess', 10, 69886, 1319, 1184, -382.42, -500.53, 136.91, 0.0, 0, 0, 30327, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 14, 36660, 1319, 1184, -403.39, -487.7, 114.59, 3.0215, 0, 0, 22991, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 41221, 1319, 1184, -335.64, -501.54, 152.41, -0.8323, 0, 0, 23952, 0, 219, 219, 0, 0, null, null, false),
  -- The 12 marauders of goal 253, which bezgelor brings by a script. Each stands at one of the 12
  -- places with the most of the 160 sightings of the Normal Novaburn Corsair and Plunderer pages,
  -- sightings within 5 units taken together (this project's guess), and on the client's floor
  -- there.
  ('retail_record', 0, 23453, 1319, 1541, 9807.0, -942.56, 5111.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9817.0, -942.61, 5109.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-63', '20170902072031', true),
  ('retail_record', 0, 23453, 1319, 1541, 9742.0, -942.60, 5107.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9788.0, -942.64, 5111.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9823.0, -942.60, 5108.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9762.0, -942.64, 5100.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9759.0, -942.45, 5108.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23453, 1319, 1541, 9798.0, -942.64, 5111.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23454, 1319, 1541, 9767.0, -942.63, 5109.0, 0.0, 0, 0, 25050, 0, 395, 395, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-plunderer-64', '20150416233354', true),
  ('retail_record', 0, 23454, 1319, 1541, 9774.0, -942.63, 5109.0, 0.0, 0, 0, 25050, 0, 395, 395, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-plunderer-64', '20150416233354', true),
  ('retail_record', 0, 23453, 1319, 1541, 9751.0, -942.62, 5107.0, 0.0, 0, 0, 21472, 0, 448, 448, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-corsair-64', '20150416230936', true),
  ('retail_record', 0, 23454, 1319, 1541, 9805.0, -942.56, 5103.0, 0.0, 0, 0, 25050, 0, 395, 395, 0, 0, 'http://www.jabbithole.com/npcs/novaburn-plunderer-64', '20150416233354', true);

insert into content.boss_ability (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  (23455, 32867, 'auto', 0, 0, 0, 0, 100, 'bezgelor_guess'),
  (23455, 32868, 'auto', 1, 0, 0, 0, 100, 'bezgelor_guess'),
  (23455, 35727, 'special', 0, 6000, 16000, 0, 100, 'bezgelor_guess'),
  (23455, 34131, 'special', 1, 11000, 16000, 0, 100, 'bezgelor_guess'),
  (23455, 49410, 'special', 2, 15000, 20000, 0, 100, 'bezgelor_guess'),
  (23513, 53425, 'special', 0, 9000, 15000, 0, 100, 'bezgelor_guess');

insert into content.dungeon (world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius, circle_source, fall_height, fall_height_source, finder_map_id, source)
values
  (1319, 16970, 36660, true, null, null, null, null, null, null, null, 'bezgelor');

insert into content.dungeon_entrance (creature_id, world_id, position, return_location_id, faction_id, source)
values
  -- Each transport returns a player of one faction: the Creature2 rows of 36642 and 51805 name
  -- the Exile (167), that of 23765 the Dominion (166), and 51752 shares InstancePortal 15 with
  -- 23765.
  (36642, 1319, 1, 28792, 167, 'server_choice'),
  (51805, 1319, 2, 38032, 167, 'server_choice'),
  (23765, 1319, 3, 22151, 166, 'server_choice'),
  (51752, 1319, 4, 41306, 166, 'server_choice');

insert into content.dungeon_event (event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver, medal_gold, medal_source, source)
values
  (108, 1319, 4702, 1200000, null, null, null, null, 'client');

insert into content.dungeon_goal (objective_id, event_id, step, position, kind, creature_ids, creature_source, creature_weights, weight_source, location_id, location_source, area_zone_id, area_x, area_z, area_radius, area_source, source)
values
  (1441, 108, 1, 1, 'used_of', '{41201,23532}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1442, 108, 2, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (253, 108, 3, 1, 'named', '{23453,23454}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (254, 108, 4, 1, 'named', '{23455}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (262, 108, 5, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1440, 108, 6, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (656, 108, 7, 1, 'used_of', '{29512,29578,29579,29581,29582,29583,29585,29586,29587}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1439, 108, 8, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (256, 108, 9, 1, 'named', '{23536,23514,23500,69080,69079,69077}', 'bezgelor_guess', '{5,3,1,5,3,1}', 'bezgelor_guess', null, null, null, null, null, null, null, 'bezgelor_guess'),
  (257, 108, 10, 1, 'named', '{23513,69078}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (5134, 108, 11, 1, 'arrived', '{}', null, null, null, null, null, null, -382.42, 136.91, 5.0, 'bezgelor_guess', 'bezgelor_guess');

-- The quest goal of Outpost M-13's expedition (Quest2 10125) counts at the win.
insert into content.dungeon_quest_goal (quest2_id, objective_id, event_id, opens_goal_id, source)
values
  (10125, 19343, 108, null, 'bezgelor_guess');

insert into content.dungeon_door (event_id, creature_id, prop, source)
values
  (108, 22494, 1057013, 'bezgelor');

insert into content.dungeon_door (event_id, creature_id, prop, used_creature_id, source)
values
  -- A use of the Door Controls (Creature2 41221) opens the gate of the barracks (prop 2502137).
  (108, 22494, 2502137, 41221, 'bezgelor_guess');

insert into content.dungeon_window (event_id, creature_id, from_goal_id, until_goal_id, source)
values
  (108, 23451, 253, null, 'bezgelor_guess'),
  (108, 23455, 254, null, 'bezgelor_guess'),
  (108, 23500, 1440, null, 'bezgelor_guess'),
  (108, 23511, 1440, null, 'bezgelor_guess'),
  (108, 23513, 257, null, 'bezgelor_guess'),
  (108, 23514, 1440, null, 'bezgelor_guess'),
  (108, 23532, 5134, null, 'bezgelor_guess'),
  (108, 23536, 1440, null, 'bezgelor_guess'),
  (108, 23539, 1440, null, 'bezgelor_guess'),
  (108, 23560, 1440, null, 'bezgelor_guess'),
  (108, 23626, 1440, null, 'bezgelor_guess'),
  (108, 29468, 1440, null, 'bezgelor_guess'),
  (108, 29469, 1440, null, 'bezgelor_guess'),
  (108, 29470, 1440, null, 'bezgelor_guess'),
  (108, 29471, 1440, null, 'bezgelor_guess'),
  (108, 29477, 1440, null, 'bezgelor_guess'),
  (108, 29512, 1440, null, 'bezgelor_guess'),
  (108, 29578, 1440, null, 'bezgelor_guess'),
  (108, 29579, 1440, null, 'bezgelor_guess'),
  (108, 29581, 1440, null, 'bezgelor_guess'),
  (108, 29582, 1440, null, 'bezgelor_guess'),
  (108, 29583, 1440, null, 'bezgelor_guess'),
  (108, 29585, 1440, null, 'bezgelor_guess'),
  (108, 29586, 1440, null, 'bezgelor_guess'),
  (108, 29587, 1440, null, 'bezgelor_guess'),
  (108, 29718, 1440, null, 'bezgelor_guess'),
  (108, 36660, 5134, null, 'bezgelor_guess'),
  (108, 41221, 1439, null, 'bezgelor_guess'),
  (108, 69886, 5134, null, 'bezgelor_guess'),
  (108, 23453, 253, null, 'server_choice'),
  (108, 23454, 253, null, 'server_choice');

insert into content.dungeon_pad (creature_id, world_id, landing_location_id, after_goal_id, source)
values
  -- The Exit Panel takes its user to the asteroid once Rorgh is dead (WorldLocation2 17129, 0.3
  -- units from the landing bezgelor measures in the client).
  (23470, 1319, 17129, 254, 'bezgelor_guess');
