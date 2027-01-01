-- The teleporter pads of the quests of levels 8 to 17 and of the three sim cores, the places
-- that count a quest goal beside its own markers, the creatures that stand because a goal needs
-- them, and the stands of the Augmentation Avatar and of the Memory Core Fragments.
--
-- Pads: 16 pairs, each both ways. A way in is `client` where the client names both ends (a marker
-- of a goal or a QuestDirection entry the pad, WorldZone.worldLocation2IdExit the landing); the
-- landings 16000 and 41718 are bezgelor's, as is every way back, which no record of the client
-- names.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (18545, 20522, 'client'),
  (20522, 18545, 'bezgelor'),
  (18762, 20521, 'client'),
  (20521, 18762, 'bezgelor'),
  (19426, 20523, 'client'),
  (20523, 19426, 'bezgelor'),
  (24937, 24938, 'client'),
  (24938, 24937, 'bezgelor'),
  (24935, 24936, 'client'),
  (24936, 24935, 'bezgelor'),
  (25080, 25081, 'client'),
  (25081, 25080, 'bezgelor'),
  (25082, 25083, 'client'),
  (25083, 25082, 'bezgelor'),
  (25084, 25464, 'client'),
  (25464, 25084, 'bezgelor'),
  (25763, 25764, 'client'),
  (25764, 25763, 'bezgelor'),
  (41154, 38357, 'client'),
  (38357, 41154, 'bezgelor'),
  (16051, 16000, 'bezgelor'),
  (16000, 16051, 'bezgelor'),
  (25326, 26540, 'client'),
  (26540, 25326, 'bezgelor'),
  (25383, 26552, 'client'),
  (26552, 25383, 'bezgelor'),
  (25453, 26555, 'client'),
  (26555, 25453, 'bezgelor'),
  (38355, 38356, 'client'),
  (38356, 38355, 'bezgelor'),
  (41717, 41718, 'bezgelor'),
  (41718, 41717, 'bezgelor');

create table content.place_goal_marker (
  objective_id integer not null,
  world_location2_id integer not null,
  source text not null,
  constraint place_goal_marker_pkey primary key (objective_id, world_location2_id),
  constraint place_goal_marker_ids_are_positive
    check (objective_id > 0 and world_location2_id > 0),
  constraint place_goal_marker_source_is_a_content_source
    foreign key (source) references content.content_source (name)
);
comment on table content.place_goal_marker is
  'A place that counts a quest goal to reach a place, beside the goal''s own markers.';
comment on column content.place_goal_marker.objective_id is
  'The quest goal (QuestObjective), one of type 22.';
comment on column content.place_goal_marker.world_location2_id is
  'The place (WorldLocation2) whose circle counts the goal.';
comment on column content.place_goal_marker.source is
  'Where the row comes from.';

-- Seven goals have no marker, and their text names the place: the landing of a teleporter, or
-- the level it goes back to (9097 by QuestDirection 146 of goal 9093, not by its own). 8489
-- at its landing is the server's choice. 12734 counts at either wing of QuestDirection 110. The
-- marker of 12971 and 12974 is the pad's own, so a step on it may carry the player off before
-- the goal counts: they count at the landing too, a server choice.
insert into content.place_goal_marker (objective_id, world_location2_id, source)
values
  (8489, 20522, 'server_choice'),
  (8609, 20521, 'client'),
  (9088, 24938, 'client'),
  (9092, 24937, 'client'),
  (9093, 24936, 'client'),
  (9097, 24935, 'client'),
  (12615, 25464, 'client'),
  (12734, 25459, 'client'),
  (12734, 25993, 'client'),
  (12971, 26552, 'server_choice'),
  (12974, 26555, 'server_choice');

create table content.standing_creature (
  creature_id integer not null,
  objective_id integer not null,
  source text not null,
  constraint standing_creature_pkey primary key (creature_id),
  constraint standing_creature_ids_are_positive
    check (creature_id > 0 and objective_id > 0),
  constraint standing_creature_source_is_a_content_source
    foreign key (source) references content.content_source (name)
);
comment on table content.standing_creature is
  'A creature that stands in the world, whatever its faction, because a quest goal needs it.';
comment on column content.standing_creature.creature_id is 'The creature (Creature2).';
comment on column content.standing_creature.objective_id is
  'The quest goal (QuestObjective) that names it.';
comment on column content.standing_creature.source is 'Where the row comes from.';

-- Each is Friendly to both player factions, gives and receives no quest and links no objective.
-- The goal names it: the talk goals 12706 to 12708 and 12712 and 12715, or the reward pane of
-- the cast goals 10369 to 10372 of quest 6660.
-- 32994 and 33183 stand by these rows and the stands below, whatever the header of migration
-- 0191 says of them.
insert into content.standing_creature (creature_id, objective_id, source)
values
  (30808, 10369, 'client'),
  (31721, 10369, 'client'),
  (32970, 12706, 'client'),
  (32971, 12708, 'client'),
  (32975, 12707, 'client'),
  (32994, 12712, 'client'),
  (33183, 12715, 'client');

-- The Augmentation Avatar of the lower level (quest 6969, goal 12715) stands at marker 25498
-- with the marker's facing, the display the one entry of its display group. The Memory Core
-- Fragments (quest 5993, six needed) stand at 12 of the places of the retail page, which prints
-- x and z cut to whole metres and no height or facing: each height is the floor the client's
-- files give at the place (`scripts/data/dungeon_scan.py floors`), and the facing is a guess.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 0, 33183, 51, 4848, 2810.37, -1303.28, -1478.67,
    3.14159, 0, 0, 24954, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5279.0, -1230.71, 472.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5273.0, -1230.71, 449.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5251.0, -1230.71, 456.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5259.0, -1230.71, 470.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5274.0, -1230.71, 469.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5227.0, -1230.71, 476.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5264.0, -1230.71, 418.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5282.0, -1230.71, 398.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5283.0, -1230.71, 440.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5294.0, -1230.47, 462.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5271.0, -1230.71, 490.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  ),
  (
    'retail_record', 8, 33847, 22, 483, -5240.0, -1230.71, 464.0,
    0, 0, 0, 26945, 0, 219, 219, 0, 0,
    'http://www.jabbithole.com/npcs/memory-core-fragment-15', '20170902213719', true
  );
