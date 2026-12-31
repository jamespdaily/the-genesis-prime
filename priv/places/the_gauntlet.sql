-- The Gauntlet: the client's expedition of PublicEvent 446, World 2183. A row marked
-- `bezgelor` or `bezgelor_guess` is from bezgelor 35b068943.
--
-- Left out: goals 1822 and 1834, which are not run; the 10 Golden Skulls (Creature2 49375),
-- whose goal is not run; the Bash Brothers (48454, 48458), whose goal is left out, with the kit
-- of 48454; Stitch (48590), who is in no goal's TargetGroup and on no retail page of the place;
-- and the kits of 48516 and 49214, who do not stand.
--
-- Gap: The Gauntlet runs the same fights every time: the Bash Brothers, The Handler, the Charnel Chamber with its three bosses, Pyro and Maniac, and Showtime never come
-- Gap: The Gauntlet has no Golden Skulls, tokens, score, Splorg or dance-off, and saving a contestant counts nothing
-- Gap: The Gauntlet has no electric beams, announcer, cameras, penalty boxes or flight cinematic
-- Gap: The Gauntlet's Swarm Pit has no waves: its 15 creatures stand at once, and its goal ends with three named ones
-- Gap: all gates of The Gauntlet are open from the start, as which step opened which is in neither the client nor the retail record
-- Gap: both teams of The Gauntlet are seen, where retail showed only the opposing one
-- Gap: there is no way out of The Gauntlet before its end, and a second exit that retail players saw in the shuttle is not placed
-- Gap: one player who stands still holds up The Gauntlet's goals 1818, 1842, 1977, 1857 and 1858 for the whole group
-- Gap: 10 of the 35 specials of The Gauntlet's creatures are left out, so Jakra, Zynri and the Darkspur Bandits have only the guessed attack, and Shock King has the creature formula's health where retail pages give 82,094
-- Gap: The Gauntlet is not in the group finder, has no Veteran version or medals and does not scale a level 50 player down, its timer runs from the event's start, and where its teams, most of its arena creatures and the heights of its products stand are guesses

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 48580, 2183, 2620, 541.01, 0.22, -513.61, 0.0, 0, 0, 21338, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 48945, 2183, 2613, -1007.07, 0.08, 811.81, 0.0, 0, 0, 24603, 9071, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 48950, 2183, 2613, -1001.07, 0.12, 811.81, 0.0, 0, 0, 26446, 9082, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49220, 2183, 2616, -929.11, 4.91, 1028.23, -2.0944, 0, 0, 29399, 7896, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49221, 2183, 2616, -949.89, 4.91, 1028.23, 2.0944, 0, 0, 22666, 7857, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49222, 2183, 2616, -939.5, 4.94, 1010.23, 0.0, 0, 0, 27037, 8508, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49212, 2183, 2616, -925.36, 4.91, 1036.37, -2.3562, 0, 0, 28954, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49213, 2183, 2616, -958.82, 4.91, 1027.41, 1.8326, 0, 0, 26022, 9043, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49209, 2183, 2616, -953.64, 5.08, 1008.09, 0.7854, 0, 0, 25682, 9042, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 49209, 2183, 2616, -920.18, 5.03, 1017.05, -1.309, 0, 0, 25682, 9042, 218, 218, 0, 0, null, null, false),
  ('retail_record', 10, 48682, 2183, 2615, -1003.0, 2.62, 1120.0, 0.0, 0, 0, 25024, 0, 219, 219, 0, 0, 'http://www.jabbithole.com:80/npcs/door-lock-134', '20170622093346', true),
  -- The Door Lock 48683 stands at height 6.04, the height of the client's own gate in its hall
  -- (prop 39423507830019; a guess): the floor the import finds, -0.15, is the hull's below the
  -- hall.
  ('retail_record', 10, 48683, 2183, 2618, -1084.0, 6.04, 1139.0, 0.0, 0, 0, 25024, 0, 219, 219, 0, 0, 'http://www.jabbithole.com:80/npcs/door-lock-134', '20170622093346', true),
  ('retail_record', 10, 48684, 2183, 2618, -929.0, 6.0, 1139.0, 0.0, 0, 0, 25024, 0, 219, 219, 0, 0, 'http://www.jabbithole.com:80/npcs/door-lock-134', '20170622093346', true),
  ('bezgelor_guess', 0, 48461, 2183, 2609, -1001.08, 0.0, 1063.78, -1.5708, 0, 0, 22879, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48833, 2183, 2609, -1005.23, 0.0, 1069.49, -2.8274, 0, 0, 21322, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48835, 2183, 2609, -1011.93, 0.0, 1067.31, 2.1991, 0, 0, 28247, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48842, 2183, 2609, -1011.93, 0.0, 1060.25, 0.9425, 0, 0, 28778, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48843, 2183, 2609, -1005.23, 0.0, 1058.07, -0.3142, 0, 0, 21737, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48765, 2183, 2609, -1004.61, 0.0, 1071.39, -2.8274, 0, 0, 21852, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48844, 2183, 2609, -1013.55, 0.0, 1068.48, 2.1991, 0, 0, 28734, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48863, 2183, 2609, -1013.55, 0.0, 1059.08, 0.9425, 0, 0, 21687, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48865, 2183, 2609, -1004.61, 0.0, 1056.17, -0.3142, 0, 0, 21703, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48866, 2183, 2609, -999.08, 0.0, 1063.78, -1.5708, 0, 0, 21480, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48793, 2183, 2609, -1015.17, 0.0, 1069.66, 2.1991, 0, 0, 22003, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48867, 2183, 2609, -1015.17, 0.0, 1057.9, 0.9425, 0, 0, 21583, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48833, 2183, 2609, -1003.99, 0.0, 1054.27, -0.3142, 0, 0, 21322, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48835, 2183, 2609, -997.08, 0.0, 1063.78, -1.5708, 0, 0, 28247, 0, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48842, 2183, 2609, -1003.99, 0.0, 1073.29, -2.8274, 0, 0, 28778, 0, 218, 218, 0, 0, null, null, false),
  ('retail_record', 10, 49536, 2183, 2611, -1016.0, -0.01, 945.0, 0.0, 0, 0, 29600, 0, 0, 0, 0, 0, 'http://www.jabbithole.com:80/npcs/endorse-plushie-grund-134', '20170622103901', true),
  ('retail_record', 10, 49573, 2183, 2611, -1023.0, 0.19, 948.0, 0.0, 0, 0, 26784, 0, 0, 0, 0, 0, 'http://www.jabbithole.com:80/npcs/endorse-hanging-skull-134', '20170622111007', true),
  ('bezgelor_guess', 0, 48689, 2183, 2614, -1039.82, -0.09, 967.04, -1.5708, 0, 0, 25452, 8918, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48695, 2183, 2614, -1053.32, -0.07, 974.83, 2.618, 0, 0, 25471, 8933, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48697, 2183, 2614, -1053.32, -0.07, 959.25, 0.5236, 0, 0, 25474, 8936, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48721, 2183, 2614, -1044.32, -0.07, 974.83, -2.618, 0, 0, 22291, 7680, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48723, 2183, 2614, -1057.82, -0.07, 967.04, 1.5708, 0, 0, 26051, 8623, 218, 218, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48728, 2183, 2614, -1044.32, -0.07, 959.25, -0.5236, 0, 0, 29221, 8993, 218, 218, 0, 0, null, null, false),
  ('bezgelor', 0, 48588, 2183, 2612, -1007.35, -0.51, 867.15, 0.0, 0, 0, 28954, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48589, 2183, 2612, -1001.35, -0.51, 867.15, -0.4049, 0, 0, 25101, 9414, 219, 219, 0, 0, null, null, false),
  ('bezgelor_guess', 0, 48591, 2183, 2612, -1010.35, -1.56, 872.35, 0.3281, 0, 0, 24997, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 48557, 2183, 2612, -1015.35, -1.56, 869.15, 0.5882, 0, 0, 26397, 8325, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 48558, 2183, 2612, -999.35, -1.53, 869.15, -0.5882, 0, 0, 26397, 9192, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 48554, 2183, 2612, -1007.35, -0.51, 867.15, 0.0, 0, 0, 27751, 0, 219, 219, 0, 0, null, null, false),
  ('client', 4, 22494, 2183, 2623, 529.1, 0.02, -507.98, -1.5708, 0, 0, 24764, 0, 219, 219, 1859723859200, 0, null, null, false),
  ('client', 4, 22494, 2183, 2623, 529.13, 0.01, -507.8, 1.5708, 0, 0, 24764, 0, 219, 219, 2100242027776, 0, null, null, false),
  ('client', 4, 48512, 2183, 2615, -1007.3, 2.67, 1118.49, 0.0, 0, 0, 28548, 0, 219, 219, 38062003197187, 0, null, null, false),
  ('client', 4, 48512, 2183, 2609, -1007.32, 2.67, 1081.66, 0.0, 0, 0, 28548, 0, 219, 219, 33058366297347, 0, null, null, false),
  ('client', 4, 48512, 2183, 2609, -1006.82, 0.0, 1046.1, -3.1416, 0, 0, 28548, 0, 219, 219, 33045481395459, 0, null, null, false),
  ('client', 4, 48512, 2183, 2610, -1003.65, 0.48, 1007.57, 1.0123, 0, 0, 28548, 0, 219, 219, 32770603488515, 0, null, null, false),
  ('client', 4, 48512, 2183, 2614, -1030.78, 0.0, 967.38, 1.5708, 0, 0, 28548, 0, 219, 219, 31185760556291, 0, null, null, false),
  ('client', 4, 48512, 2183, 2614, -1035.68, 0.0, 963.69, 2.5621, 0, 0, 28548, 0, 219, 219, 31413393822979, 0, null, null, false),
  ('client', 4, 48512, 2183, 2611, -1007.35, 0.48, 925.03, 0.0, 0, 0, 28548, 0, 219, 219, 29897270367491, 0, null, null, false),
  ('client', 4, 48512, 2183, 2612, -1009.95, 0.48, 838.61, -1.9548, 0, 0, 28548, 0, 219, 219, 36863707321603, 0, null, null, false),
  ('client', 4, 48512, 2183, 2619, -1066.36, 2.61, 967.44, 1.5708, 0, 0, 28548, 0, 219, 219, 31671091860739, 0, null, null, false),
  ('client', 4, 48512, 2183, 2617, -953.79, 0.0, 966.94, -1.5708, 0, 0, 28548, 0, 219, 219, 31933084865795, 0, null, null, false),
  ('client', 4, 48512, 2183, 2611, -984.7, 0.0, 963.93, 2.7175, 0, 0, 28548, 0, 219, 219, 32753423619331, 0, null, null, false),
  ('client', 4, 48512, 2183, 2612, -997.4, 1.5, 898.15, -0.0035, 0, 0, 28548, 0, 219, 219, 34553014916355, 0, null, null, false),
  ('client', 4, 48512, 2183, 2612, -1016.98, 1.5, 898.11, 3.1294, 0, 0, 28548, 0, 219, 219, 34557309883651, 0, null, null, false),
  ('client', 4, 48512, 2183, 2616, -962.96, 5.3, 1003.51, -1.597, 0, 0, 28548, 0, 219, 219, 34673274000643, 0, null, null, false),
  ('client', 4, 48512, 2183, 2611, -972.88, 5.3, 1003.55, -2.0752, 0, 0, 28548, 0, 219, 219, 34681863935235, 0, null, null, false),
  ('client', 4, 48512, 2183, 2612, -1016.43, 1.5, 863.75, 3.1294, 0, 0, 28548, 0, 219, 219, 35291749291267, 0, null, null, false),
  ('client', 4, 48512, 2183, 2612, -997.83, 1.5, 863.91, -0.0035, 0, 0, 28548, 0, 219, 219, 35296044258563, 0, null, null, false),
  ('client', 4, 48512, 2183, 2618, -956.08, 6.04, 1139.15, -1.5708, 0, 0, 28548, 0, 219, 219, 39414917895427, 0, null, null, false),
  ('client', 4, 48512, 2183, 2618, -1058.01, 6.04, 1139.73, 1.5708, 0, 0, 28548, 0, 219, 219, 39423507830019, 0, null, null, false),
  -- The three products that have no place by their sighting, and the exit, Creature2 48933, which
  -- the client offers only while event 446 is not active. Guess, each: its height and its facing.
  ('retail_record', 10, 49218, 2183, 2611, -1018.0, 2.04, 949.0, 0.0, 0, 0, 29092, 0, 0, 0, 0, 0, 'http://www.jabbithole.com:80/npcs/endorse-beverage-134', '20170622105248', true),
  ('retail_record', 10, 49429, 2183, 2611, -1023.0, 0.19, 953.0, 0.0, 0, 0, 29589, 0, 0, 0, 0, 0, 'http://www.jabbithole.com:80/npcs/endorse-grundwich-134', '20170622100306', true),
  ('retail_record', 10, 49486, 2183, 2611, -1018.0, 2.04, 946.0, 0.0, 0, 0, 29591, 0, 0, 0, 0, 0, 'http://www.jabbithole.com:80/npcs/endorse-gauntlet-homegame-134', '20170622103045', true),
  ('retail_record', 14, 48933, 2183, 2613, -1003.0, 0.08, 800.0, 0.0, 0, 0, 23861, 0, 219, 219, 0, 0, 'http://www.jabbithole.com:80/npcs/leave-the-gauntlet-134', '20170622094316', true);

insert into content.creature_faction (creature_id, faction_id, source)
values
  -- 218 "Hates Player" for the six bosses, whose own 219 is Friendly to both sides; 170 for the
  -- team a player of the Exiles attacks and 171 for the one a player of the Dominion attacks
  -- (Faction2Relationship 685, 686, 770 and 771).
  (48554, 218, 'server_choice'),
  (48557, 218, 'server_choice'),
  (48558, 218, 'server_choice'),
  (48588, 218, 'server_choice'),
  (48589, 218, 'server_choice'),
  (48591, 218, 'server_choice'),
  (48689, 170, 'server_choice'),
  (48695, 170, 'server_choice'),
  (48697, 170, 'server_choice'),
  (48721, 171, 'server_choice'),
  (48723, 171, 'server_choice'),
  (48728, 171, 'server_choice');

insert into content.boss_ability (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source)
values
  (48554, 55371, 'special', 0, 5000, 37500, 0, 100, 'bezgelor_guess'),
  (48554, 55531, 'special', 1, 9500, 37500, 0, 100, 'bezgelor_guess'),
  (48554, 55401, 'special', 2, 18500, 37500, 0, 100, 'bezgelor_guess'),
  (48554, 74700, 'special', 3, 27500, 37500, 0, 100, 'bezgelor_guess'),
  (48554, 74724, 'special', 4, 32000, 37500, 0, 100, 'bezgelor_guess'),
  (48557, 50103, 'special', 0, 5000, 24000, 0, 100, 'bezgelor_guess'),
  (48557, 51329, 'special', 1, 9500, 24000, 0, 100, 'bezgelor_guess'),
  (48557, 50007, 'special', 2, 14000, 24000, 0, 100, 'bezgelor_guess'),
  (48558, 50103, 'special', 0, 5000, 24000, 0, 100, 'bezgelor_guess'),
  (48558, 50007, 'special', 1, 14000, 24000, 0, 100, 'bezgelor_guess'),
  (48558, 51329, 'special', 2, 18500, 24000, 0, 100, 'bezgelor_guess'),
  (48588, 50103, 'special', 0, 5000, 15000, 0, 100, 'bezgelor_guess'),
  (48588, 35717, 'special', 1, 9500, 15000, 0, 100, 'bezgelor_guess'),
  (48589, 52448, 'special', 0, 3000, 11000, 0, 100, 'bezgelor_guess'),
  (48589, 34552, 'special', 1, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (48591, 54212, 'special', 0, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (48695, 34131, 'special', 0, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (48697, 54241, 'special', 0, 3000, 11000, 0, 100, 'bezgelor_guess'),
  (48697, 54299, 'special', 1, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (48723, 34131, 'special', 0, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (48728, 54241, 'special', 0, 3000, 11000, 0, 100, 'bezgelor_guess'),
  (48728, 54299, 'special', 1, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (49212, 49792, 'special', 0, 3000, 11000, 0, 100, 'bezgelor_guess'),
  (49212, 49928, 'special', 1, 6500, 11000, 0, 100, 'bezgelor_guess'),
  (49213, 51828, 'special', 0, 3000, 7500, 0, 100, 'bezgelor_guess');

insert into content.dungeon (world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius, circle_source, fall_height, fall_height_source, finder_map_id, source)
values
  (2183, 38838, 48933, true, null, null, null, null, null, null, null, 'server_choice');

insert into content.dungeon_entrance (creature_id, world_id, position, return_location_id, faction_id, source)
values
  (49827, 2183, 1, 39638, null, 'server_choice');

insert into content.dungeon_event (event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver, medal_gold, medal_source, source)
values
  (446, 2183, 4707, 1200000, null, null, null, null, 'client');

insert into content.dungeon_goal (objective_id, event_id, step, position, kind, creature_ids, creature_source, creature_weights, weight_source, location_id, location_source, landing_location_id, landing_source, area_zone_id, area_x, area_z, area_radius, area_source, source)
values
  (1821, 446, 1, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1818, 446, 2, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1819, 446, 3, 1, 'arrived', '{}', null, null, null, null, null, 38910, 'bezgelor_guess', null, null, null, null, null, 'bezgelor_guess'),
  (1837, 446, 4, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1842, 446, 5, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1854, 446, 6, 1, 'named', '{48461,48765,48793,69237,69239,69240}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1977, 446, 7, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1857, 446, 8, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1835, 446, 9, 1, 'named', '{48689,48695,48697,48721,48723,48728,69286,69287,69288,69289,69290,69291}', 'bezgelor_guess', null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1858, 446, 10, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1869, 446, 11, 1, 'counted', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1871, 446, 12, 1, 'counted', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1874, 446, 13, 1, 'counted', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1914, 446, 14, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1915, 446, 14, 2, 'used', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (2001, 446, null, 1, 'used', '{}', null, null, null, null, null, null, null, null, null, null, null, null, 'bezgelor_guess');

-- The quest goals of The Gauntlet's expedition (Quest2 10132): the first counts when goal 1837,
-- "Activate Switches", opens, the second at the win.
insert into content.dungeon_quest_goal (quest2_id, objective_id, event_id, opens_goal_id, source)
values
  (10132, 19357, 446, 1837, 'server_choice'),
  (10132, 19358, 446, null, 'bezgelor_guess');

insert into content.dungeon_door (event_id, creature_id, prop, source)
values
  (446, 22494, 1859723859200, 'bezgelor'),
  (446, 22494, 2100242027776, 'bezgelor'),
  (446, 48512, 38062003197187, 'bezgelor'),
  (446, 48512, 33058366297347, 'bezgelor'),
  (446, 48512, 33045481395459, 'bezgelor'),
  (446, 48512, 32770603488515, 'bezgelor'),
  (446, 48512, 31185760556291, 'bezgelor'),
  (446, 48512, 31413393822979, 'bezgelor'),
  (446, 48512, 29897270367491, 'bezgelor'),
  (446, 48512, 36863707321603, 'bezgelor'),
  (446, 48512, 31671091860739, 'bezgelor'),
  (446, 48512, 31933084865795, 'bezgelor'),
  (446, 48512, 32753423619331, 'bezgelor'),
  (446, 48512, 34553014916355, 'bezgelor'),
  (446, 48512, 34557309883651, 'bezgelor'),
  (446, 48512, 34673274000643, 'bezgelor'),
  (446, 48512, 34681863935235, 'bezgelor'),
  (446, 48512, 35291749291267, 'bezgelor'),
  (446, 48512, 35296044258563, 'bezgelor'),
  (446, 48512, 39414917895427, 'bezgelor'),
  (446, 48512, 39423507830019, 'bezgelor');

insert into content.dungeon_window (event_id, creature_id, from_goal_id, until_goal_id, source)
values
  (446, 48461, 1854, null, 'bezgelor_guess'),
  (446, 48554, 1874, null, 'bezgelor_guess'),
  (446, 48557, 1871, null, 'bezgelor_guess'),
  (446, 48558, 1871, null, 'bezgelor_guess'),
  (446, 48588, 1869, null, 'bezgelor_guess'),
  (446, 48589, 1869, null, 'bezgelor_guess'),
  (446, 48591, 1869, null, 'bezgelor_guess'),
  (446, 48682, 1837, null, 'bezgelor_guess'),
  (446, 48683, 1837, null, 'bezgelor_guess'),
  (446, 48684, 1837, null, 'bezgelor_guess'),
  (446, 48689, 1835, null, 'bezgelor_guess'),
  (446, 48695, 1835, null, 'bezgelor_guess'),
  (446, 48697, 1835, null, 'bezgelor_guess'),
  (446, 48721, 1835, null, 'bezgelor_guess'),
  (446, 48723, 1835, null, 'bezgelor_guess'),
  (446, 48728, 1835, null, 'bezgelor_guess'),
  (446, 48765, 1854, null, 'bezgelor_guess'),
  (446, 48793, 1854, null, 'bezgelor_guess'),
  (446, 48833, 1854, null, 'bezgelor_guess'),
  (446, 48835, 1854, null, 'bezgelor_guess'),
  (446, 48842, 1854, null, 'bezgelor_guess'),
  (446, 48843, 1854, null, 'bezgelor_guess'),
  (446, 48844, 1854, null, 'bezgelor_guess'),
  (446, 48863, 1854, null, 'bezgelor_guess'),
  (446, 48865, 1854, null, 'bezgelor_guess'),
  (446, 48866, 1854, null, 'bezgelor_guess'),
  (446, 48867, 1854, null, 'bezgelor_guess'),
  (446, 49218, 1977, null, 'bezgelor_guess'),
  (446, 49429, 1977, null, 'bezgelor_guess'),
  (446, 49486, 1977, null, 'bezgelor_guess'),
  (446, 49536, 1977, null, 'bezgelor_guess'),
  (446, 49573, 1977, null, 'bezgelor_guess'),
  -- Each judge waits for their own goal.
  (446, 48945, 1914, null, 'server_choice'),
  (446, 48950, 1915, null, 'server_choice');
