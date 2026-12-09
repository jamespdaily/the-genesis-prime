-- The titles a character owns, one row for each title of the client's owned-title set (0x18B
-- carries the set at a play, 0x18A one title; opcode.0x18b, opcode.0x18a).
--
-- A row is the title's id and the revoked bit the client's entry carries. The remaining time of
-- a title with a lifetime is not stored: no row of that kind is written (the grant refuses the
-- titles whose CharacterTitle row has a lifetime), so every row here is one the client holds
-- for good until a revoke sets the bit. The id is the 14 bits both messages give it, so an id
-- of 0 or above 16383 has no entry on the wire and the table refuses it. Whether a
-- CharacterTitle row exists for the id is not decided here: world entry leaves out the id its
-- table lacks.
create table character_title (
  character_id bigint not null,
  title_id integer not null,
  revoked boolean not null default false,
  constraint character_title_pkey primary key (character_id, title_id),
  constraint character_title_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_title_id_fits_14_bits
    check (title_id between 1 and 16383)
);
comment on table character_title is 'The titles a character owns, one row for each; the owned set the client is sent at a play is these rows, in title id order.';
comment on column character_title.title_id is 'The CharacterTitle row, as the client''s table numbers it, from 1 to 16383 (14 bits on the wire); whether it exists is not decided here.';
comment on column character_title.revoked is 'The revoked bit of the client''s entry: true once the title was taken back, which a later save of the same title leaves as it is.';
