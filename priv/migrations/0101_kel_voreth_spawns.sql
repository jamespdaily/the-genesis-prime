-- The creatures and the exit portal of the Ruins of Kel Voreth (world 1336).
--
-- Every row: faction, display and outfit are its Creature2 row's: factionId, and the
-- first entry of its display group and of its outfit group. Guess: it faces rotation 0.
-- Guess: its area is that of the nearest WorldLocation2 row of world 1336 whose
-- worldZoneId is a WorldZone row.
--
-- Bosses (`client`): Grond 32534, Drokk 32536 and Trogun 32531 at WorldLocation2 25145,
-- 25324 and 25325. Guess: a boss stands on its anchor.
--
-- Exit portal (`retail_record`, no page): Creature2 40771, a static object of unit type 14, at a
-- retail tester's in-game /loc, from bezgelor's Kel Voreth data. Guess: it stands from
-- the start, whether or not a boss has died.
--
-- Trash (`retail_record` with its page): Jabbithole's sightings in the dungeon, from the
-- pages whose name holds Voreth (not Skeleton, and not the forge, war supplies or
-- monitoring station) or starts with Enslaved. The sighting with the most others within
-- 20 takes them as one place, again until none is left. A place with 5 sightings or
-- more has one creature, of the name seen most there, at the sighting of that name's
-- most seen page nearest the place's middle. y is the client's ground there, except at
-- three places (two of 32547, one of 32618) on a structure, where y is that of a retail
-- tester's /loc within 4, from bezgelor's data. Guess: the radius 20 and the least count 5. Guess: Kel Voreth
-- Slave is Creature2 32621, of the rows with that name.
--
-- Blood Pit gladiators 51068 and necromancers 50991 (`retail_record`, no page): x, y and
-- z are a retail tester's in-game /loc, from bezgelor's data.
--
-- Blood Pit slaves 37119, 37121, 37123, 37125 and 37127 (`server_choice`): three by each
-- gladiator. Their places are guesses, from bezgelor's data; y is the client's ground.
--
-- Gap: the player meets no Darkwitch Gurka (Creature2 33049), no patrols, no packs of trash, and no doors or props.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('client', 0, 32534, 1336, 1662, 195.41, -899.36, 225.65, 0, 0, 0, 27715, 0, 691, 691, 0, 0, null, null, false),
  ('client', 0, 32536, 1336, 4789, 596.36, -882.84, 976.53, 0, 0, 0, 27104, 0, 691, 691, 0, 0, null, null, false),
  ('client', 0, 32531, 1336, 4790, -24.77, -736.46, 990.32, 0, 0, 0, 29203, 0, 691, 691, 0, 0, null, null, false),
  ('retail_record', 14, 40771, 1336, 4790, -15.03, -733.58, 1009.12, 0, 0, 0, 26914, 0, 219, 219, 0, 0, null, null, true),
  ('retail_record', 0, 51453, 1336, 1660, 461, -858.96, 824, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-gladiator-21-veteran', '20181117035915', true),
  ('retail_record', 0, 32614, 1336, 1661, 128, -787.21, 772, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-blinded-slaver-21-veteran', '20181218073730', true),
  ('retail_record', 0, 32547, 1336, 1660, 669, -873.59, 775, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21-veteran', '20170914144817', true),
  ('retail_record', 0, 51432, 1336, 1661, 295, -814.96, 656, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-necromancer-21-veteran', '20170429200939', true),
  ('retail_record', 0, 37110, 1336, 4789, 575, -882.84, 926, 0, 0, 0, 24399, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-protector-21-veteran', '20181117032727', true),
  ('retail_record', 0, 32547, 1336, 1660, 609, -863.09, 612, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21-veteran', '20170914144817', true),
  ('retail_record', 0, 37791, 1336, 4789, 619, -882.84, 926, 0, 0, 0, 23881, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/enslaved-probe-21-veteran', '20170914144358', true),
  ('retail_record', 0, 32555, 1336, 4790, 77, -757.34, 889, 0, 0, 0, 23276, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-battlesworn-21-veteran', '20181115091939', true),
  ('retail_record', 0, 51453, 1336, 1660, 515, -874.09, 508, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-gladiator-21-veteran', '20181117035915', true),
  ('retail_record', 0, 32555, 1336, 4790, 143, -787.21, 828, 0, 0, 0, 23276, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-battlesworn-21', '20170914135324', true),
  ('retail_record', 0, 51453, 1336, 4790, 154, -772.21, 928, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-gladiator-21-veteran', '20181117035915', true),
  ('retail_record', 0, 32618, 1336, 1661, 223, -799.23, 748, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21-veteran', '20181218072712', true),
  ('retail_record', 0, 32614, 1336, 1661, 182, -812.34, 663, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-blinded-slaver-21-veteran', '20181218073730', true),
  ('retail_record', 0, 37791, 1336, 1660, 495, -856.07, 435, 0, 0, 0, 23881, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/enslaved-probe-21-veteran', '20170914144358', true),
  ('retail_record', 0, 32727, 1336, 1661, 435, -841.65, 748, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-warhound-21-veteran', '20181225200847', true),
  ('retail_record', 0, 32618, 1336, 4790, 44, -772.21, 812, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21-veteran', '20181218072712', true),
  ('retail_record', 0, 32727, 1336, 1661, 273, -814.96, 730, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-warhound-21-veteran', '20181225200847', true),
  ('retail_record', 0, 37113, 1336, 4789, 629, -877.84, 794, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21-veteran', '20181115093918', true),
  ('retail_record', 0, 32555, 1336, 4790, 95, -757.34, 911, 0, 0, 0, 23276, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-battlesworn-21', '20170914135324', true),
  ('retail_record', 0, 32727, 1336, 1661, 412, -822.9, 673, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-warhound-21-veteran', '20181225200847', true),
  ('retail_record', 0, 32606, 1336, 1661, 227, -787.21, 850, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 51432, 1336, 1660, 664, -874.09, 587, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-necromancer-21-veteran', '20170429200939', true),
  ('retail_record', 0, 32547, 1336, 4789, 629, -877.84, 834, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21', '20170911221803', true),
  ('retail_record', 0, 32727, 1336, 1661, 306, -814.96, 602, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-warhound-21-veteran', '20181225200847', true),
  ('retail_record', 0, 32606, 1336, 1661, 250, -814.96, 665, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 32606, 1336, 1661, 268, -814.96, 703, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 37791, 1336, 1660, 529, -860.65, 434, 0, 0, 0, 23881, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/enslaved-probe-21-veteran', '20170914144358', true),
  ('retail_record', 0, 51432, 1336, 1660, 595, -861.96, 699, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-necromancer-21-veteran', '20170429200939', true),
  ('retail_record', 0, 32606, 1336, 1661, 424, -833.21, 714, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 37113, 1336, 4789, 656, -873.65, 865, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21-veteran', '20181115093918', true),
  ('retail_record', 0, 37110, 1336, 4789, 552, -877.84, 799, 0, 0, 0, 24399, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-protector-21-veteran', '20181117032727', true),
  ('retail_record', 0, 37791, 1336, 1660, 688, -862.46, 718, 0, 0, 0, 23881, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/enslaved-probe-21-veteran', '20170914144358', true),
  ('retail_record', 0, 32618, 1336, 1661, 259, -787.21, 856, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21', '20180208140512', true),
  ('retail_record', 0, 32614, 1336, 1661, 312, -812.21, 806, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-blinded-slaver-21-veteran', '20181218073730', true),
  ('retail_record', 0, 37113, 1336, 1660, 629, -876.65, 518, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21-veteran', '20181115093918', true),
  ('retail_record', 0, 32547, 1336, 1660, 574, -874.21, 512, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21-veteran', '20170914144817', true),
  ('retail_record', 0, 37110, 1336, 1660, 589, -873.59, 756, 0, 0, 0, 24399, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-protector-21', '20181228020608', true),
  ('retail_record', 0, 32606, 1336, 1661, 280, -814.96, 635, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 37113, 1336, 1660, 596, -877.46, 542, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21', '20181228014413', true),
  ('retail_record', 0, 32614, 1336, 4790, 120, -787.21, 812, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-blinded-slaver-21-veteran', '20181218073730', true),
  ('retail_record', 0, 32727, 1336, 1661, 177, -787.21, 835, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-warhound-21-veteran', '20181225200847', true),
  ('retail_record', 0, 37113, 1336, 1660, 601, -874.78, 486, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21', '20181228014413', true),
  ('retail_record', 0, 32547, 1336, 1660, 634, -877.59, 537, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21', '20170911221803', true),
  ('retail_record', 0, 32547, 1336, 1660, 647, -863.08, 616, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21', '20170911221803', true),
  ('retail_record', 0, 51453, 1336, 4790, 167, -772.21, 904, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-gladiator-21', '20170914145129', true),
  ('retail_record', 0, 37113, 1336, 1660, 682, -869.71, 750, 0, 0, 0, 23868, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-augmentor-21', '20181228014413', true),
  ('retail_record', 0, 32618, 1336, 4790, 30, -770.84, 864, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21-veteran', '20181218072712', true),
  ('retail_record', 0, 32606, 1336, 1661, 233, -814.96, 662, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21-veteran', '20181225201035', true),
  ('retail_record', 0, 32727, 1336, 1661, 243, -814.96, 727, 0, 0, 0, 24732, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-warhound-21', '20170902211305', true),
  ('retail_record', 0, 32618, 1336, 4790, 33, -741.46, 938, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21', '20180208140512', true),
  ('retail_record', 0, 32618, 1336, 1661, 115, -787.21, 709, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-darkwitch-21', '20180208140512', true),
  ('retail_record', 0, 32614, 1336, 1661, 176, -792.46, 729, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-blinded-slaver-21-veteran', '20181218073730', true),
  ('retail_record', 0, 51432, 1336, 1661, 291, -814.81, 679, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-necromancer-21-veteran', '20170429200939', true),
  ('retail_record', 0, 32606, 1336, 1661, 291, -814.52, 746, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21', '20180129054325', true),
  ('retail_record', 0, 32606, 1336, 1661, 333, -814.96, 603, 0, 0, 0, 23275, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/voreth-beastmaster-21', '20180129054325', true),
  ('retail_record', 0, 32547, 1336, 4789, 651, -882.31, 895, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-mechano-slaver-21', '20170911221803', true),
  ('retail_record', 0, 37791, 1336, 1660, 709, -862.67, 691, 0, 0, 0, 23881, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-probe-21', '20180201074845', true),
  ('retail_record', 0, 37110, 1336, 1660, 731, -861.28, 728, 0, 0, 0, 24399, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-protector-21-veteran', '20181117032727', true),
  ('retail_record', 0, 32555, 1336, 4790, -8, -741.46, 984, 0, 0, 0, 23276, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-battlesworn-21', '20170914135324', true),
  ('retail_record', 0, 32614, 1336, 4790, 73, -772.21, 807, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-blinded-slaver-21', '20170902172306', true),
  ('retail_record', 0, 51453, 1336, 4790, 131, -772.21, 945, 0, 0, 0, 23274, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-gladiator-21', '20170914145129', true),
  ('retail_record', 0, 32614, 1336, 1661, 133, -787.21, 753, 0, 0, 0, 23348, 0, 691, 691, 0, 0, 'http://www.jabbithole.com/npcs/voreth-blinded-slaver-21', '20170902172306', true),
  ('retail_record', 0, 32621, 1336, 1661, 156, -787.21, 796, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/kel-voreth-slave-21', '20171201094201', true),
  ('retail_record', 0, 37110, 1336, 4789, 599, -882.84, 954, 0, 0, 0, 24399, 0, 691, 691, 0, 0, 'http://www.jabbithole.com:80/npcs/enslaved-protector-21', '20181228020608', true),
  ('retail_record', 0, 51068, 1336, 1662, 195.91, -898.33, 154.59, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 51068, 1336, 1662, 252.7, -898.61, 204.6, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 51068, 1336, 1662, 263.9, -897.61, 253.72, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 51068, 1336, 1662, 224.51, -898.15, 290.08, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 51068, 1336, 1662, 189.33, -898.56, 284.31, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 51068, 1336, 1662, 148.81, -898.59, 240.92, 0, 0, 0, 23274, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 50991, 1336, 1662, 170.21, -898.05, 290.39, 0, 0, 0, 23348, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 50991, 1336, 1662, 256.51, -891.9, 289.23, 0, 0, 0, 23348, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 50991, 1336, 1662, 280.69, -898.58, 206.66, 0, 0, 0, 23348, 0, 691, 691, 0, 0, null, null, true),
  ('retail_record', 0, 50991, 1336, 1662, 207.66, -899.54, 236.63, 0, 0, 0, 23348, 0, 691, 691, 0, 0, null, null, true),
  ('server_choice', 0, 37119, 1336, 1662, 197.17, -898.34, 157.31, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37121, 1336, 1662, 198.63, -898.38, 153.33, 0, 0, 0, 29399, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37123, 1336, 1662, 193.19, -898.34, 155.85, 0, 0, 0, 25897, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37125, 1336, 1662, 253.86, -898.71, 207.37, 0, 0, 0, 25726, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37127, 1336, 1662, 255.47, -898.55, 203.44, 0, 0, 0, 25769, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37119, 1336, 1662, 249.93, -898.83, 205.76, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37121, 1336, 1662, 265.46, -897.34, 256.28, 0, 0, 0, 29399, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37123, 1336, 1662, 266.46, -897.67, 252.16, 0, 0, 0, 25897, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37125, 1336, 1662, 261.34, -897.53, 255.28, 0, 0, 0, 25726, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37127, 1336, 1662, 224.06, -898.15, 293.05, 0, 0, 0, 25769, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37119, 1336, 1662, 227.48, -897.94, 290.53, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37121, 1336, 1662, 221.54, -898.23, 289.63, 0, 0, 0, 29399, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37123, 1336, 1662, 187.38, -898.59, 282.03, 0, 0, 0, 25897, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37125, 1336, 1662, 187.05, -898.46, 286.26, 0, 0, 0, 25726, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37127, 1336, 1662, 191.61, -898.69, 282.36, 0, 0, 0, 25769, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37119, 1336, 1662, 150.26, -898.47, 238.29, 0, 0, 0, 25913, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37121, 1336, 1662, 146.18, -898.7, 239.47, 0, 0, 0, 29399, 9044, 691, 691, 0, 0, null, null, false),
  ('server_choice', 0, 37123, 1336, 1662, 151.44, -898.5, 242.37, 0, 0, 0, 25897, 9044, 691, 691, 0, 0, null, null, false);
