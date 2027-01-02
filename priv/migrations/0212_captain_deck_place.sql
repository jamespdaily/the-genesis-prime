-- Quest 8539's step to reach the captain (QuestObjective 15120) has one marker, the ship's door
-- outside (WorldLocation2 32779). The saved captain waits on the entry deck of the Fist of
-- Azrion, at the marker QuestDirection 488 names (WorldLocation2 34325), where the step also
-- counts.
insert into content.place_goal_marker (objective_id, world_location2_id, source)
values (15120, 34325, 'client');
