-- A character's neighbours, one row for each home and character it lists: the character named has
-- this level in that home. A link is mutual, so it is two rows, made and deleted together.
--
-- The level is the client's own set: 0 Normal, 1 Roommate and 2 Account
-- (HousingLib.NeighborPermissionLevel).
create table "character".residence_neighbour (
  residence_id bigint not null,
  character_id bigint not null,
  permission smallint not null default 0,
  constraint residence_neighbour_pkey primary key (residence_id, character_id),
  constraint residence_neighbour_residence_exists foreign key (residence_id)
    references "character".residence (residence_id) on delete cascade,
  constraint residence_neighbour_character_exists foreign key (character_id)
    references "character".character (character_id) on delete cascade,
  constraint residence_neighbour_permission_is_named_by_the_client check (permission between 0 and 2)
);
create index residence_neighbour_character_id on "character".residence_neighbour (character_id);

comment on table "character".residence_neighbour is
  'The neighbours of a home, one row each: the level a character has in it. A link is two rows, one in each home.';
comment on column "character".residence_neighbour.residence_id is 'The home; the row goes with it.';
comment on column "character".residence_neighbour.character_id is 'The neighbour; the row goes with that character.';
comment on column "character".residence_neighbour.permission is 'The client''s level: 0 Normal, 1 Roommate, 2 Account.';
