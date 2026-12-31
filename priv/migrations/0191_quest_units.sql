-- The stands of 15 creatures and objects that quests wait for.
--
-- Whitevale (World 51): the ten Fuses (quest 5577, QuestObjective 8222, TargetGroup 2578),
-- the Explosive Charge Areas (quest 5375, QuestObjective 7894, count 8, TargetGroup 2343) and
-- the Gelidar Pearls 24294, which give quest 5586. Celestion (51): the Identity Module 33948
-- (quest 6970, QuestObjective 12794). Deradune (22): the Eldan Datacube Fragments 25248
-- (quest 5694, QuestObjective 8491, count 6). Ellevar (22): the Recombinated Canimid 32986
-- (quest 6881, QuestObjective 12614).
--
-- A `client` stand is at its objective's marker (WorldLocation2 17787, 26012 and 26368), with
-- the marker's facing. A `retail_record` stand is at a place of its Jabbithole page
-- (`page_url`), which prints x and z cut to whole metres and no height or facing:
-- - each height is the floor the client's files give at the place
--   (`scripts/data/dungeon_scan.py floors`);
-- - which Fuse stands at which place of the page `fuse-2` is bezgelor's;
-- - the page of the charges has nine places: the eight inside the objective's circle
--   (WorldLocation2 16850, radius 90) stand, and (2464, -989) is outside it. No floor lies
--   under (2329, -1025), so that charge stands at (2330, -1023).
-- A facing with no source is 0 and `facing_guess` is true. The level of the Canimid is the one
-- level of its Creature2 row. Faction, display and outfit are the client's rows.
--
-- Missing: the Odd Squirg (Creature2 46670), which receives quests 8811 and 8817, has no
-- stand, because their goal cannot be done. A cast of their button's spell (Spell4 45285 or
-- 45317) puts a row with flags bit 2 on the caster (Spell4Effects 105307 or 105406), which
-- lasts until removed, and the spell's CasterCast (Prerequisite 18877 or 18889) refuses a
-- press while the caster is under it. Nothing in the client's tables removes it, so the
-- second of the ten casts is refused. Missing: the server's rule for when that cast ends.
-- Missing: the server starts no unit of creation type 9, a taxi, so the Stinger Transport
-- (Creature2 18515), the Greenbough Guardian (31734) and the Dominion Escort Ship (29977) have
-- no stand. Quests 4930 (with 8800 behind it), 6805 and 6562 wait for them.
-- Missing: the server does not start a creature that is Friendly to both player factions,
-- gives and receives no quest and links no objective, when only a talk goal names it. So the
-- Augmentation Avatar (Creature2 33183, QuestObjective 12715) has no stand, and Creature2
-- 32994 (QuestObjective 12712), placed at its marker, does not start. Quest 6969 cannot be
-- done; quest 6970 and the quests behind it wait for it.
-- Missing: one Gelidar Pearls stands, at the marker; the page `gelidar-pearls-2` has 39 places.
-- Missing: no walk over the client's floors leads from Agent Lex to the charges, so how a
-- player enters the Viscera Enclave (quests 5375 and 5374) is open.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'retail_record', 10, 24284, 51, 1253, 3925.0, -941.59, -234.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24389, 51, 1253, 3813.0, -929.4, -394.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24390, 51, 1253, 3629.0, -936.97, -330.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24391, 51, 1253, 3806.0, -940.59, -228.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24392, 51, 1253, 3938.0, -942.84, -283.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24393, 51, 1253, 3692.0, -927.78, -389.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24394, 51, 1253, 3611.0, -937.12, -297.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24395, 51, 1253, 3673.0, -938.06, -253.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24396, 51, 1253, 3889.0, -936.84, -174.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 24397, 51, 1253, 3791.0, -935.47, -328.0,
    0, 0, 0, 24404, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/fuse-2', '20170916184657', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2400.0, -1039.70, -978.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2358.0, -1046.86, -1023.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2306.0, -1042.97, -966.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2378.0, -1039.95, -905.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2330.0, -1046.22, -1023.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2379.0, -1051.83, -971.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2334.0, -1048.59, -955.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 10, 22733, 51, 1178, 2405.0, -1037.30, -926.0,
    0, 0, 0, 27794, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/explosive-charge-area-2', '20170916185458', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -5006.0, -1208.59, -1788.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -5033.0, -1208.65, -1806.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4999.0, -1208.81, -1815.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4991.0, -1205.77, -1761.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -5030.0, -1206.14, -1751.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -5019.0, -1206.14, -1707.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4974.0, -1208.63, -1796.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4931.0, -1208.66, -1746.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4943.0, -1208.76, -1714.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4971.0, -1208.76, -1716.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4972.0, -1208.76, -1745.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'retail_record', 8, 25248, 22, 1294, -4945.0, -1208.81, -1794.0,
    0, 0, 0, 24695, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/eldan-datacube-fragment-389', '20170913054217', true
  ),
  (
    'client', 8, 24294, 51, 1775, 4152.853, -973.26, -218.537,
    0, 0, 0, 22922, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 0, 32986, 22, 1695, -2909.262, -952.14, -2575.693,
    0, 0, 0, 24063, 0, 291, 291, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 33948, 51, 1755, 2701.064, -1494.86, -1256.45,
    0, 0, 0, 24340, 0, 219, 219, 0, 0,
    null, null, false
  );

-- The level (stat 10) of the one stand of creation type 0.
insert into content.spawn_stat (spawn_id, stat, value)
select stand.id, 10, its.level
from content.spawn as stand
join (values (32986, 11)) as its (creature_id, level) using (creature_id);
