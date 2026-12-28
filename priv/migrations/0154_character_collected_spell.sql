-- The spells a character has collected, its mounts, one row for each spell. A character that
-- collected none has no row.
--
-- A spell's position is its place in the character's collection, from 0, and never changes:
-- the client names a collected spell by the bag index that the position gives, and keeps what
-- the player bound to that index. A row is written with the spend of the item that gave the
-- spell, in one transaction, so the item and the spell never disagree.
create table "character".character_collected_spell (
  character_id bigint not null,
  spell4_id integer not null,
  position integer not null,
  constraint character_collected_spell_pkey
    primary key (character_id, spell4_id),
  constraint character_collected_spell_position_holds_one_spell
    unique (character_id, position),
  constraint character_collected_spell_character_exists
    foreign key (character_id) references "character"."character" (character_id)
    on delete cascade,
  constraint character_collected_spell_id_is_positive
    check (spell4_id > 0),
  constraint character_collected_spell_position_is_not_negative
    check (position >= 0)
);

comment on table "character".character_collected_spell is
  'The spells each character has collected, its mounts.';
comment on column "character".character_collected_spell.spell4_id is
  'The spell, as the client''s Spell4 table numbers it; whether a spell exists is not decided here.';
comment on column "character".character_collected_spell.position is
  'The place of the spell in the collection, from 0, which never changes.';
