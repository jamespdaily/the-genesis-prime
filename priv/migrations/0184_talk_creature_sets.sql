-- The creatures of the talk goals by creature set, and the Calmwater chanters' spawns.
--
-- QuestObjective 8895 (type 18, quest 5853 The Calmwater Ritual, count 3) talks to
-- TargetGroup 2787, and QuestObjectives 11515 and 11516 (type 18, quest 6671 A Fiery Escape,
-- count 1 each) to TargetGroups 3665 and 3666. Each group is type 9 with one word: 25575,
-- 30923 and 30924 (`TargetGroup.type.9`). The client keeps no table of which creature has
-- which value, so each set_id is the server's own pick: the one word of the creature's group.
--
-- Which creature is a member: the text of objective 8895 names Creature2 34846
-- (`$m(creature=34846)`, text 223874), the Calmwater Lightning Chanter, so its source is
-- `client`. Jabbithole's page of quest 6671 names "Trapped Aurin" in Western and Eastern
-- Embertree, and the places of its pages `trapped-aurin-439` and `trapped-aurin-441` match the
-- stored stands of Creature2 31523 and 31524 (client text "Embertree 1") and of 31525 and
-- 31526 ("Embertree 2"), so their source is `retail_record`.
--
-- Missing: a freed tree's Trapped Aurin stay in sight until quest 6671 is achieved. Prerequisites
-- 11373 and 11372 hide them at progress 1 and 2 of its hidden objective 11517, which the server
-- completes only after every other required goal.
insert into content.creature_set (creature_id, set_id, source) values
  (34846, 25575, 'client'),
  (31523, 30923, 'retail_record'),
  (31524, 30923, 'retail_record'),
  (31525, 30924, 'retail_record'),
  (31526, 30924, 'retail_record');

-- The world database holds no spawn of the chanter. Three stand in World 51, area 1314.
--
-- x and z are from Jabbithole's pages `calmwater-lightning-chanter-2` (captured 2016-07-15
-- 10:37:59) and `calmwater-lightningchanter-2` (captured 2017-06-14 19:55:27): (2724, 1177),
-- (2714, 1184) and (2734, 1183). bezgelor stores each with half a unit added, but for the x of
-- the third, and its values are kept here. The heights and the facings are bezgelor's; it marks the facings as its own guess (`facing_guess` is true), and
-- the pages give neither. The faction (325) is the client's Creature2 row, the display (27136)
-- the one entry of its display group 29330, and the outfit 0.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'retail_record', 0, 34846, 51, 1314, 2724.5, -1072.563, 1177.5,
    -3.116718, 0, 0, 27136, 0, 325, 325, 0, 0,
    'http://www.jabbithole.com/npcs/calmwater-lightning-chanter-2', '20160715103759', true
  ),
  (
    'retail_record', 0, 34846, 51, 1314, 2714.5, -1072.25, 1184.5,
    -2.057829, 0, 0, 27136, 0, 325, 325, 0, 0,
    'http://www.jabbithole.com/npcs/calmwater-lightning-chanter-2', '20160715103759', true
  ),
  (
    'retail_record', 0, 34846, 51, 1314, 2734.0, -1072.2, 1183.5,
    2.183491, 0, 0, 27136, 0, 325, 325, 0, 0,
    'http://www.jabbithole.com/npcs/calmwater-lightning-chanter-2', '20160715103759', true
  );
