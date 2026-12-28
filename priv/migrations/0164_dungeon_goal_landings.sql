-- Where the group of a dungeon or an expedition is taken when a goal opens: a WorldLocation2
-- row of the same world. A goal has at most one. Only a goal of a step has one, since a bonus
-- goal moves nobody.

alter table content.dungeon_goal
  add column landing_location_id integer,
  add column landing_source text,
  add constraint dungeon_goal_landing_source_is_a_content_source
    foreign key (landing_source) references content.content_source (name),
  add constraint dungeon_goal_landings_have_their_source check (
    (landing_location_id is null) = (landing_source is null)),
  add constraint dungeon_goal_landing_id_is_positive check (landing_location_id > 0),
  add constraint dungeon_goal_only_a_step_has_a_landing check (
    landing_location_id is null or step is not null);
