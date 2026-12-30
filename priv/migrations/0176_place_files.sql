-- A place's content is one file of `priv/places`, which holds the place's rows whole and is
-- edited in place; a migration changes only the shape of its tables. The script that applies
-- the migrations puts each file in (scripts/data/apply_migrations.sh).
--
-- `place` names the file a row comes from, which the script sets while it runs the file; a row
-- of a migration has none. A place file replaces its place: the script deletes every row that
-- names it, and the rows of the other dungeon tables go with their place's row. A creature
-- that stands in two places has one faction row and one row for each ability, so those rows
-- belong to a migration and name no place.

alter table content.spawn add column place text not null default coalesce(current_setting('content.place', true), '');
alter table content.boss_ability add column place text not null default coalesce(current_setting('content.place', true), '');
alter table content.creature_faction add column place text not null default coalesce(current_setting('content.place', true), '');
alter table content.dungeon add column place text not null default coalesce(current_setting('content.place', true), '');

comment on column content.spawn.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration. A creature that stands in two places has its rows in a migration: a place file replaces every row that names it.';
comment on column content.boss_ability.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration. A creature that stands in two places has its rows in a migration: a place file replaces every row that names it.';
comment on column content.creature_faction.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration. A creature that stands in two places has its rows in a migration: a place file replaces every row that names it.';
comment on column content.dungeon.place is 'The place file a row comes from (priv/places, by its name), empty for a row of a migration. A creature that stands in two places has its rows in a migration: a place file replaces every row that names it.';

-- A dungeon's rows go with it.
alter table dungeon_door
  drop constraint dungeon_door_event_is_stored,
  add constraint dungeon_door_event_is_stored
    FOREIGN KEY (event_id) REFERENCES dungeon_event(event_id) on delete cascade;
alter table dungeon_door_goal
  drop constraint dungeon_door_goal_door_is_stored,
  add constraint dungeon_door_goal_door_is_stored
    FOREIGN KEY (event_id, creature_id, prop) REFERENCES dungeon_door(event_id, creature_id, prop) on delete cascade;
alter table dungeon_entrance
  drop constraint dungeon_entrance_dungeon_is_stored,
  add constraint dungeon_entrance_dungeon_is_stored
    FOREIGN KEY (world_id) REFERENCES dungeon(world_id) on delete cascade;
alter table dungeon_event
  drop constraint dungeon_event_dungeon_is_stored,
  add constraint dungeon_event_dungeon_is_stored
    FOREIGN KEY (world_id) REFERENCES dungeon(world_id) on delete cascade;
alter table dungeon_goal
  drop constraint dungeon_goal_event_is_stored,
  add constraint dungeon_goal_event_is_stored
    FOREIGN KEY (event_id) REFERENCES dungeon_event(event_id) on delete cascade;
alter table dungeon_pad
  drop constraint dungeon_pad_dungeon_is_stored,
  add constraint dungeon_pad_dungeon_is_stored
    FOREIGN KEY (world_id) REFERENCES dungeon(world_id) on delete cascade;
alter table dungeon_walk
  drop constraint dungeon_walk_opens_with_a_goal_of_its_event,
  add constraint dungeon_walk_opens_with_a_goal_of_its_event
    FOREIGN KEY (event_id, opens_goal_id) REFERENCES dungeon_goal(event_id, objective_id) on delete cascade;
alter table dungeon_walk_ambush
  drop constraint dungeon_walk_ambush_part_is_stored,
  add constraint dungeon_walk_ambush_part_is_stored
    FOREIGN KEY (event_id, creature_id, "position") REFERENCES dungeon_walk_part(event_id, creature_id, "position") on delete cascade;
alter table dungeon_walk_part
  drop constraint dungeon_walk_part_walk_is_stored,
  add constraint dungeon_walk_part_walk_is_stored
    FOREIGN KEY (event_id, creature_id) REFERENCES dungeon_walk(event_id, creature_id) on delete cascade;
alter table dungeon_window
  drop constraint dungeon_window_opens_with_a_goal_of_its_event,
  add constraint dungeon_window_opens_with_a_goal_of_its_event
    FOREIGN KEY (event_id, from_goal_id) REFERENCES dungeon_goal(event_id, objective_id) on delete cascade;
alter table dungeon_window
  drop constraint dungeon_window_shuts_with_a_goal_of_its_event,
  add constraint dungeon_window_shuts_with_a_goal_of_its_event
    FOREIGN KEY (event_id, until_goal_id) REFERENCES dungeon_goal(event_id, objective_id) on delete cascade;

-- The Gauntlet (World 2183) and Outpost M-13 (World 1319) leave the database: their place
-- files hold them.
delete from content.dungeon where world_id = 2183;
delete from content.boss_ability where creature_id in (select creature_id from content.spawn where world_id = 2183);
delete from content.creature_faction where creature_id in (select creature_id from content.spawn where world_id = 2183);
delete from content.spawn where world_id = 2183;
delete from content.boss_ability where creature_id in (select creature_id from content.spawn where world_id = 1319);
delete from content.dungeon where world_id = 1319;
delete from content.spawn where world_id = 1319;
