-- A stored place of a quest goal may count farther than its own circle, and the first goal of
-- With Great Power has two stored places.
--
-- QuestObjective 15041 of quest 8357 is to engage the Defiled World Destroyer. It has no
-- marker, and no client data ties its trigger area to a place.
--   34961: the circle the goal's own text links, so the one place the client sends the player
--   to for it. Its own circle and height limit count.
--   33909: the marker of the quest's next goal, which has radius 1 and stands 60 m above the
--   destroyer. It counts within 100 m, so that a player who goes to the destroyer itself
--   engages it. The place and the reach are the server's choice.
alter table content.place_goal_marker
  add column reach double precision,
  add constraint place_goal_marker_reach_is_positive check (reach > 0);
comment on column content.place_goal_marker.reach is
  'How far from the place''s point the row counts the goal, to the side and above and below, in metres; null for the place''s own circle.';

insert into content.place_goal_marker (objective_id, world_location2_id, source, reach)
values
  (15041, 34961, 'client', null),
  (15041, 33909, 'server_choice', 100);
