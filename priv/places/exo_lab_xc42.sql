-- Exo-Lab XC42 (World 1833), which the Unstable Ground of Flamedancer Enclave leads into: Kevo,
-- the Augmented Human who gives "Defenders of the Cube" (Quest2 7384) and the constructs its
-- goal counts. Written by hand. Each creature is one the retail records name in the lab
-- (Jabbithole's zone 327), at one of the places their sightings name, on the floor of the
-- client's models there (scripts/data/dungeon_scan.py floors 1833; the lab has no ground);
-- which sightings are used, how many and every facing are guesses.
-- Faction is the client's row, display and outfit one entry of the creature's groups. The
-- area is the room's WorldZone: 4240 the west room, 4238 the centre hall, 4237 the east
-- room, 4239 the north room.
--
-- The two kill rows count "Defeat Kevo" (QuestObjective 13899 and 13670), a scripted goal
-- whose pane lists Kevo (TargetGroup 8888) and that no marker places.
--
-- Gap: "Learn the fate of the Elder Cube" of quests 7376 and 7377 is done as soon as Kevo is dead, as its scene is not played
-- Gap: Artemis Zin and Dorian Walker do not stand in Exo-Lab XC42, so Zin is located by reaching the place: the client's rows of theirs for the lab are not known
-- Gap: the Eldan Probe Constructs, the Eldan Information Construct and the supply drop of Exo-Lab XC42 do not stand, and no goal needs them
-- Gap: the floor of the Unstable Ground does not break: the press carries the player off, where the client has a teleporter pod 8.7 m under it
-- Gap: all players share one Exo-Lab XC42, where the client has an instance portal, so a second player may wait for Kevo to come back
-- Gap: the number of constructs in Exo-Lab XC42, their places and every facing are guesses, nobody patrols, and Kevo and the constructs have only the guessed attack
-- Gap: the east pod of Exo-Lab XC42 carries nobody
-- Gap: Exo-Lab XC42 has no Holocrypt of its own: a player who takes one wakes where they entered
-- Gap: the route bot does not take the way into Exo-Lab XC42, as it reads no zone exit, so its survey stops at goals 13656 and 15226

insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('retail_record', 0, 36265, 1833, 4239, 18.0, -0.08, -10.0, 0.0, 0, 0, 26075, 9548, 1064, 1064, 0, 0, 'http://www.jabbithole.com/npcs/kevo-327', '20170901232220', true),
  ('retail_record', 10, 36606, 1833, 4237, 119.0, -9.55, 190.0, 0.0, 0, 0, 26092, 9149, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/augmented-human-327', '20150418094021', true),
  ('retail_record', 0, 35924, 1833, 4240, -154.0, 8.12, 100.0, 0.0, 0, 0, 30426, 0, 1115, 1115, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-guardian-327', '20170915135434', true),
  ('retail_record', 0, 35924, 1833, 4238, 16.0, -0.85, 135.0, 0.0, 0, 0, 30426, 0, 1115, 1115, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-guardian-327', '20170915135434', true),
  ('retail_record', 0, 35925, 1833, 4240, -137.0, 8.13, 141.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35925, 1833, 4240, -165.0, 7.76, 119.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35925, 1833, 4238, -20.0, -0.85, 123.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35925, 1833, 4238, -15.0, -0.85, 120.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35925, 1833, 4237, 112.0, -9.5, 128.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35925, 1833, 4237, 117.0, -9.5, 139.0, 0.0, 0, 0, 30426, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-protector-327', '20160410205434', true),
  ('retail_record', 0, 35927, 1833, 4240, -160.0, 7.76, 126.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-neutralization-module-327', '20170915172428', true),
  ('retail_record', 0, 35927, 1833, 4238, 44.0, -3.16, 120.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-neutralization-module-327', '20170915172428', true),
  ('retail_record', 0, 35927, 1833, 4238, 50.0, -4.68, 126.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-neutralization-module-327', '20170915172428', true),
  ('retail_record', 0, 35927, 1833, 4238, 22.0, -0.85, 82.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-neutralization-module-327', '20170915172428', true),
  ('retail_record', 0, 35927, 1833, 4238, 11.0, -0.85, 90.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-neutralization-module-327', '20170915172428', true),
  ('retail_record', 0, 35926, 1833, 4240, -130.0, 8.12, 142.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-repair-module-327', '20150418093649', true),
  ('retail_record', 0, 35926, 1833, 4238, -22.0, -0.53, 115.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-repair-module-327', '20150418093649', true),
  ('retail_record', 0, 35926, 1833, 4237, 113.0, -9.5, 147.0, 0.0, 0, 0, 30425, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-repair-module-327', '20150418093649', true),
  ('retail_record', 0, 35928, 1833, 4240, -170.0, 7.76, 122.0, 0.0, 0, 0, 30421, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-augmentation-construct-327', '20160410164955', true),
  ('retail_record', 0, 35928, 1833, 4237, 92.0, -9.12, 124.0, 0.0, 0, 0, 30421, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-augmentation-construct-327', '20160410164955', true),
  ('retail_record', 0, 35928, 1833, 4237, 116.0, -8.39, 164.0, 0.0, 0, 0, 30421, 0, 233, 233, 0, 0, 'http://www.jabbithole.com/npcs/elder-cube-augmentation-construct-327', '20160410164955', true);

insert into content.kill_objective (objective_id, source)
values (13899, 'server_choice'), (13670, 'server_choice');
