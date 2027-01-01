-- A stored place of a quest goal may count farther than its own circle, and the first goal of
-- With Great Power has such a place.
--
-- QuestObjective 15041 of quest 8357 is to engage the Defiled World Destroyer. It has no
-- marker, and no client data ties its trigger area to a place. It counts within 100 m of
-- WorldLocation2 33909, the marker of the quest's next goal, which has radius 1 and stands
-- 60 m above the destroyer. The place and the reach are the server's choice.
alter table content.place_goal_marker
  add column reach double precision not null default 0;
comment on column content.place_goal_marker.reach is
  'How far from the place''s point the row counts the goal, to the side and above and below, in metres; 0 for the place''s own circle.';

insert into content.place_goal_marker (objective_id, world_location2_id, source, reach)
values
  (15041, 33909, 'server_choice', 100);
