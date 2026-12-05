-- The bind point a character has set at a Transmat Terminal: the BindPoint id the client's
-- message 0x16D and the login's message 0x25E carry in 16 bits. A character that never bound
-- holds 0, which the client reads as no bind point. A bind is one fenced update of this column
-- (save_bind_point.sql); the entry sends the value, or 0 when no BindPoint row has the id.
--
-- The check allows what 16 bits hold and nothing else.

alter table character
  add column bind_point_id integer not null default 0,
  add constraint character_bind_point_id_is_16_bits check (
    bind_point_id >= 0 and bind_point_id <= 65535
  );

comment on column character.bind_point_id is
  'The BindPoint id the character has bound at a Transmat Terminal, in 16 bits as the client reads it; 0 for a character with none.';
