-- Malgrave: the creatures, people and objects of WorldZone 377 of World 1061. The rows were
-- written by
-- gleam run -m tools/import_zone -- 1061 --zone 377 priv/places/malgrave.sql
-- from bezgelor 3211739ae
-- compared with spawn.tsv e343e8f9966072cf0147fe738cb19e2ebc9987440e9f8325babda3133ddef002
-- each row checked against our retail record, the client's tables and floors, and the stored
-- stands of the world database (dev/tools/import_zone/stand_rule.gleam is the rule); this header
-- is written by hand. A row's source is as farside.sql says.
--
-- Guesses of this server: a facing of 0; a creature's level, the middle of its retail pages' range
-- kept inside its Creature2 range; the limits 2 (a floor, a page's place), 3 (one place; 4 for two
-- creatures of CreationTypeEnum 0), 50 (a circle) and 150 (a person of a name who stands already);
-- and one stand in each area, no two within 150, of a creature of CreationTypeEnum 0 that gives,
-- receives or is talked to in a quest.
--
-- Kevo (Creature2 36265) and the constructs of TargetGroup 4491 are left out: they are the
-- creatures of Exo-Lab XC42, and stand there (exo_lab_xc42.sql), not beside the way in.
-- tools/import_zone would write their rows here again.
--
-- A creature added to this file later stands double on a database whose retail stands were
-- imported before, until that import runs again.
--
-- Gap: the use step of Malgrave's quest 9141, at a museum display in Illium, cannot be done, as no unit stands for the display
-- Gap: Malgrave has no harvest nodes, and none of its objects that are not creatures

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('retail_record', 10, 35005, 1061, 1853, 946.049, -1001.15, 4371.128, 0.0582, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/holdout-wave-fight-42', '20170916042206', false),
  ('retail_record', 10, 35007, 1061, 1850, 619.443, -973.5, 3715.016, -2.1063, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-dust-storm-approaching-42', '20160412001623', false),
  ('retail_record', 10, 35009, 1061, 1855, 1106.213, -975.9, 3895.5, 2.102, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/swat-use-of-poisons-authorized-42', '20160412004953', false),
  ('retail_record', 10, 35012, 1061, 1846, 2185.102, -921.38, 3900.732, -2.8107, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-spiritual-showdown-42', '20170916043623', false),
  ('retail_record', 10, 35014, 1061, 431, 2081.125, -921.97, 3751.347, -0.0456, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/holdout-ghost-cattle-rustlin-42', '20170916044303', false),
  ('retail_record', 10, 35016, 1061, 415, 2361.989, -882.71, 4198.556, 1.2189, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/demolition-mining-made-easy-42', '20170916035706', false),
  ('retail_record', 10, 35018, 1061, 414, 2936.629, -898.67, 4174.051, 1.5494, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/holdout-the-perfect-trap-42', '20170916044612', false),
  ('retail_record', 10, 35020, 1061, 416, 3037.94, -806.59, 4474.125, 1.5916, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-whacking-the-boss-42', '20170916045115', false),
  ('retail_record', 10, 35022, 1061, 1860, 2997.854, -806.14, 4336.378, -3.0869, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/demolition-worst-maintenance-ever-42', '20170916035652', false),
  ('retail_record', 10, 35435, 1061, 430, 1580.135, -978.09, 4250.263, -0.4488, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-the-spikehorde-menace-42', '20170916045023', false),
  ('retail_record', 10, 36731, 1061, 4034, 2176.923, -814.99, 2849.18, 0.7647, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-hes-full-of-hot-air-42', '20170916044313', false),
  ('retail_record', 10, 36733, 1061, 1943, 2692.143, -848.09, 3341.578, 0.6593, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-older-than-dirt-42', '20170916044915', false),
  ('retail_record', 10, 36735, 1061, 1933, 2383.974, -876.16, 3494.716, 0.0, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-the-fire-singer-42', '20170916041215', true),
  ('retail_record', 10, 36737, 1061, 1929, 1503.084, -866.54, 2956.503, -0.4541, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/assassination-drop-in-the-bucket-42', '20170916042004', false),
  ('retail_record', 10, 36740, 1061, 1935, 1671.419, -839.09, 2671.459, 1.8326, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/swat-arachnapocalypse-42', '20170916035257', false),
  ('retail_record', 10, 36742, 1061, 1932, 1364.06, -966.06, 3112.56, 0.3316, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/swat-weaponized-loftite-42', '20170916044446', false),
  ('retail_record', 10, 36744, 1061, 1938, 2478.89, -855.31, 3000.167, -0.3791, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/swat-they-get-in-your-hair-42', '20170916044234', false),
  ('retail_record', 10, 36746, 1061, 1975, 1256.25, -856.53, 2658.527, -3.1416, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/holdout-protecting-sunsetter-junction-42', '20170916043256', false),
  ('retail_record', 10, 36748, 1061, 1933, 2775.075, -820.73, 3042.159, 1.3963, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/first-strike-stemming-the-tide-of-stemdragons-42', '20170916035001', false),
  ('retail_record', 10, 36750, 1061, 1943, 2857.476, -848.74, 3571.026, 1.3963, 0, 0, 22984, 0, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/security-honey-hunters-42', '20170916041108', false),
  ('retail_record', 10, 37056, 1061, 1936, 2057.5, -675.97, 3284.5, 0.0, 0, 0, 22945, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/statue-of-osiric-42', '20170916043849', true),
  ('retail_record', 10, 37057, 1061, 1946, 2996.5, -842.625, 3679.5, 0.0, 0, 0, 24322, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/ancient-megadroid-42', '20170916044828', true),
  ('bezgelor', 8, 35204, 1061, 1860, 3122.344, -878.57, 4199.986, 0.0, 0, 0, 28124, 0, 363, 363, 0, 0, null, null, false),
  ('bezgelor', 8, 35205, 1061, 1860, 3118.83, -879.71, 4208.472, 0.0, 0, 0, 27619, 0, 363, 363, 0, 0, null, null, false),
  ('bezgelor', 10, 34986, 1061, 1863, 3182.656, -809.58, 4588.187, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 0, 34752, 1061, 1866, 3037.5, -805.86, 4465.5, 1.5708, 0, 0, 27620, 0, 363, 363, 0, 0, 'http://www.jabbithole.com/npcs/treasure-hunter-pallavi-42', '20170916044030', false),
  ('retail_record', 0, 34752, 1061, 430, 1582.163, -974.61, 4187.058, 0.0, 0, 0, 27620, 0, 363, 363, 0, 0, 'http://www.jabbithole.com/npcs/treasure-hunter-pallavi-42', '20170916044030', true),
  ('retail_record', 10, 34896, 1061, 1867, 2776.669, -813.78, 4360.453, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/treasure-pile-42', '20170916041328', true),
  ('retail_record', 10, 35159, 1061, 2311, 2802.913, -811.09, 4249.247, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/treasure-pile-42', '20170916041328', true),
  ('retail_record', 10, 35160, 1061, 1867, 2882.275, -811.31, 4287.897, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/treasure-pile-42', '20170916041328', true),
  ('retail_record', 10, 35161, 1061, 1867, 2934.915, -809.09, 4375.871, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/treasure-pile-42', '20170916041328', true),
  ('retail_record', 10, 35162, 1061, 1867, 2914.028, -810.96, 4347.965, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/treasure-pile-42', '20170916041328', true),
  ('retail_record', 0, 35543, 1061, 1856, 737.52, -979.09, 3921.264, 0.0, 0, 0, 27619, 0, 363, 363, 0, 0, 'http://www.jabbithole.com/npcs/marshal-yatish-42', '20170916043226', true),
  ('bezgelor', 10, 42237, 1061, 1859, 407.57, -970.34, 4014.12, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42237, 1061, 1859, 410.51, -970.14, 4037.67, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42237, 1061, 1859, 424.81, -970.34, 4024.14, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 10, 42237, 1061, 1859, 435.53, -970.34, 4031.85, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/flammable-dreg-belongings-42', '20170916044925', true),
  ('bezgelor', 10, 42237, 1061, 1859, 476.55, -965.24, 4029.44, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42238, 1061, 1859, 606.935, -958.79, 4147.073, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42238, 1061, 1859, 606.935, -958.79, 4158.336, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42238, 1061, 1859, 617.647, -957.64, 4143.592, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42238, 1061, 1859, 617.647, -956.44, 4161.816, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42238, 1061, 1859, 624.267, -956.66, 4152.704, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42239, 1061, 1859, 493.04, -974.22, 4201.06, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42239, 1061, 1859, 520.94, -974.22, 4208.63, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42239, 1061, 1859, 527.38, -974.22, 4220.07, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42239, 1061, 1859, 533.81, -974.22, 4225.77, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 10, 42239, 1061, 1859, 540.59, -974.22, 4213.64, 0.0, 0, 0, 27794, 0, 219, 219, 0, 0, null, null, false),
  ('retail_record', 0, 35543, 1061, 430, 1601.76, -978.09, 4220.45, 0.0, 0, 0, 27619, 0, 363, 363, 0, 0, 'http://www.jabbithole.com/npcs/marshal-yatish-42', '20170916043226', true),
  ('retail_record', 10, 35238, 1061, 1859, 385.5, -974.61, 4048.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1859, 512.5, -976.22, 3907.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 682.5, -963.74, 3505.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 688.5, -968.9, 3812.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 701.5, -969.47, 3737.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1859, 730.5, -970.62, 4050.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 803.5, -974.28, 3922.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 827.5, -966.5, 3846.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 830.5, -956.9, 3782.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 855.5, -966.44, 4010.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 857.5, -948.26, 3637.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 904.5, -971.59, 3841.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1857, 904.5, -949.44, 3698.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 922.5, -971.05, 3891.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 989.5, -969.43, 4001.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 1039.5, -972.79, 3948.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 10, 35238, 1061, 1856, 1042.5, -967.63, 4013.5, 0.0, 0, 0, 23434, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/protostar-marketing-kit-42', '20170916044751', true),
  ('retail_record', 0, 42626, 1061, 1855, 1109.392, -973.47, 3935.948, 0.0, 0, 0, 21339, 0, 255, 255, 0, 0, 'http://www.jabbithole.com/npcs/assistant-jr-field-marketing-agent-42', '20170916045146', true),
  ('retail_record', 0, 35176, 1061, 1852, 1306.631, -914.34, 4190.17, 0.0, 0, 0, 28324, 8716, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/primo-vinos-42', '20170916034826', true),
  ('retail_record', 0, 35177, 1061, 1852, 1463.774, -907.59, 3896.182, 0.0, 0, 0, 28326, 8716, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/severus-vinos-42', '20170916040636', true),
  ('retail_record', 0, 35178, 1061, 1852, 1305.951, -908.97, 4044.428, 0.0, 0, 0, 28325, 8716, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/marcella-vinos-42', '20170916041126', true),
  ('client', 0, 41904, 1061, 1841, 1516.132, -961.5, 4036.582, 0.0, 0, 0, 28323, 8728, 170, 170, 0, 0, null, null, false),
  ('retail_record', 0, 35681, 1061, 1852, 1309.631, -914.34, 4190.17, 0.0, 0, 0, 23559, 8978, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/scout-millden-42', '20170916041320', true),
  ('bezgelor', 0, 35682, 1061, 1852, 1466.774, -907.59, 3896.182, 0.0, 0, 0, 26104, 8979, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 35683, 1061, 1852, 1308.951, -908.97, 4044.428, 0.0, 0, 0, 23370, 8980, 219, 219, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1759.819, -918.47, 3558.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1761.427, -918.5, 3564.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1761.427, -917.97, 3552.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1765.819, -917.5, 3568.393, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1765.819, -917.03, 3547.608, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1771.819, -916.74, 3570.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1771.819, -916.23, 3546.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1777.819, -916.15, 3547.608, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1777.819, -916.14, 3568.393, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1782.211, -916.31, 3552.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1782.211, -915.58, 3564.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('bezgelor', 0, 34760, 1061, 1844, 1783.819, -915.37, 3558.0, 0.0, 0, 0, 21583, 0, 198, 198, 0, 0, null, null, false),
  ('retail_record', 0, 35470, 1061, 415, 2195.5, -909.09, 4181.5, -1.0687, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2195.5, -908.86, 4184.5, -0.7477, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2196.5, -909.09, 4177.5, -1.759, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2199.5, -909.09, 4174.5, -2.7367, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2200.5, -909.09, 4185.5, -0.0935, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2202.5, -908.97, 4179.5, 2.54, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2203.5, -909.09, 4171.5, 2.815, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2208.5, -909.09, 4171.5, 2.325, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 35470, 1061, 415, 2208.5, -909.09, 4179.5, 1.4204, 0, 0, 22965, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/lightly-tazed-grazer-42', '20170916044253', false),
  ('retail_record', 0, 34740, 1061, 1848, 1887.185, -955.84, 3887.204, 0.265, 0, 0, 26017, 9026, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/ol-higgins-42', '20170916042348', false),
  ('retail_record', 0, 34765, 1061, 1848, 1876.068, -955.84, 3890.658, 0.0527, 0, 0, 26324, 9000, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/ma-higgins-42', '20160411224852', false),
  ('retail_record', 10, 36163, 1061, 1946, 2987.634, -842.51, 3682.858, 0.0, 0, 0, 24688, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/deactivated-probe-42', '20170916034953', true),
  ('bezgelor', 0, 42671, 1061, 427, 1663.127, -818.95, 2865.57, 0.0, 0, 0, 25236, 9080, 170, 170, 0, 0, null, null, false),
  ('retail_record', 0, 35877, 1061, 1939, 2294.7, -804.01, 3058.407, 0.0, 0, 0, 27619, 0, 363, 363, 0, 0, 'http://www.jabbithole.com/npcs/marshal-yatish-42', '20170916043226', true),
  ('retail_record', 0, 35921, 1061, 1941, 2012.282, -675.26, 3250.719, 0.0, 0, 0, 22757, 0, 1238, 1238, 0, 0, 'http://www.jabbithole.com/npcs/broodlord-morkhel-42', '20170902002346', true),
  ('retail_record', 0, 43059, 1061, 1936, 1821.441, -385.87, 3183.037, 0.0, 0, 0, 21328, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/whirlygig-42', '20170902082825', true),
  ('retail_record', 0, 43061, 1061, 427, 1663.78, -818.61, 2916.15, 1.5373, 0, 0, 21365, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/whirlygig-42', '20170902082825', false),
  ('retail_record', 0, 36309, 1061, 1932, 1367.409, -966.08, 3085.824, 0.0, 0, 0, 21339, 0, 255, 255, 0, 0, 'http://www.jabbithole.com/npcs/chief-mineralogist-42', '20170916044231', true),
  ('retail_record', 10, 36058, 1061, 1932, 1370.246, -966.1, 3092.164, 0.0, 0, 0, 21339, 0, 255, 255, 0, 0, 'http://www.jabbithole.com/npcs/shardspire-security-officer-42', '20170916034703', true),
  ('retail_record', 0, 53238, 1061, 4194, 1828.325, -791.77, 2472.652, -1.5603, 0, 0, 27880, 9083, 170, 170, 0, 0, 'http://www.jabbithole.com/npcs/corrigan-doon-42', '20170916035756', false),
  ('retail_record', 0, 53237, 1061, 1933, 1533.675, -852.09, 2496.354, 2.576, 0, 0, 26124, 9064, 171, 171, 0, 0, 'http://www.jabbithole.com/npcs/deadeye-brightland-42', '20160411221522', false),
  ('client', 0, 48580, 1061, 1860, 3262.283, -855.59, 4301.964, 0.0, 0, 0, 21338, 0, 219, 219, 0, 0, null, null, false);

insert into content.spawn_stat (spawn_id, stat, value)
select stand.id, 10, its.level
from content.spawn as stand
join (values
  (34740, 40),
  (34752, 49),
  (34760, 41),
  (34765, 40),
  (35176, 40),
  (35177, 40),
  (35178, 40),
  (35470, 41),
  (35543, 49),
  (35681, 35),
  (35682, 35),
  (35683, 31),
  (35877, 49),
  (35921, 43),
  (41904, 40),
  (42626, 42),
  (42671, 50),
  (43059, 45),
  (43061, 45),
  (48580, 42)
) as its (creature_id, level) using (creature_id)
where stand.place = 'malgrave';
