-- The stands of four Caretakers of Augment Facility X426 in Whitevale (World 51) and the
-- place that counts Deepfreeze Containment.
--
-- The Caretakers of quests 5824 to 5826 (Creature2 26056, 26058, 26059) and the one that
-- takes 5826 (26060) each stand at a `client` WorldLocation2 place (19460 to 19463), with
-- the place's facing. The client shows each only once the quest before it is done
-- (Prerequisite 8861 to 8864). The first, 26054, stands by the world database. A stored
-- creature that receives a quest ends the stand of another for it, so 26056 has a row too.
-- Faction, display and outfit are the client's rows.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 10, 26056, 51, 1315, 2289.445, -1028.556, 465.637,
    -0.785626, 0, 0, 24983, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 26058, 51, 1315, 2342.984, -1038.775, 750.489,
    -0.620334, 0, 0, 24983, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 26059, 51, 1315, 1925.586, -1003.617, 525.459,
    -2.504415, 0, 0, 24983, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 26060, 51, 1335, 2160.461, -1011.933, 313.0,
    -2.595933, 0, 0, 24983, 0, 219, 219, 0, 0,
    null, null, false
  );

-- QuestObjective 13147 is reached at WorldLocation2 27002, radius 1, in the middle of a
-- closed dome. 19382 has the same middle and a radius of 50, and the floor around the dome
-- is at its height: that it counts the goal too is the server's choice.
insert into content.place_goal_marker (objective_id, world_location2_id, source)
values
  (13147, 19382, 'server_choice');
