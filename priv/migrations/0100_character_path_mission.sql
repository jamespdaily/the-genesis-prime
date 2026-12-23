-- The progress of a character's path missions, one row for each mission it has counted
-- something toward. A character with no row for a mission has not started it.
--
-- A row is what the client's path log carries for a mission: completed or not, and two 32-bit
-- words whose meaning is the mission type's (a count or the bits of a checklist, and whether
-- the mission was started at its beacon). The checks name the limits of those values: a mission
-- id fits the client's 15 bits and is above 0, and each word is one 32-bit word. Whether a
-- mission exists is not decided here: the list sent to the client leaves out an id its
-- PathMission table lacks.
create table "character".character_path_mission (
  character_id bigint not null,
  path_mission_id integer not null,
  completed boolean not null,
  objective_word bigint not null,
  state_word bigint not null,
  constraint character_path_mission_pkey primary key (character_id, path_mission_id),
  constraint character_path_mission_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_path_mission_id_in_range
    check (path_mission_id between 1 and 32767),
  constraint character_path_mission_objective_word_in_range
    check (objective_word between 0 and 4294967295),
  constraint character_path_mission_state_word_in_range
    check (state_word between 0 and 4294967295)
);
comment on table character_path_mission is 'The path mission progress of a character, one row for each mission it has counted something toward.';
comment on column character_path_mission.path_mission_id is 'The PathMission row, as the client''s table numbers it; whether it exists is not decided here.';
comment on column character_path_mission.completed is 'Whether the mission is complete; a complete mission counts nothing more.';
comment on column character_path_mission.objective_word is 'The mission''s first 32-bit word as the client''s path log takes it: a count, or one bit for each checklist part.';
comment on column character_path_mission.state_word is 'The mission''s second 32-bit word as the client''s path log takes it: 1 once the mission was started at its beacon, otherwise 0.';
