-- The dungeon copy a character's saved place lies in, so that a login can ask whether that copy
-- is still in use before it enters it. A place save writes it with the place, in one statement.
alter table "character".character add column copy_instance bigint;

comment on column "character".character.copy_instance is
  'The instance of the dungeon copy the saved place lies in: the character''s own id alone, the group''s id below zero in a group; NULL for a place in no copy.';
