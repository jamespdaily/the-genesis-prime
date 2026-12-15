-- The title a character shows on its name line, which the player picks in the character window
-- (opcode.0x78e) and which every player who sees the character is shown (opcode.0x189, and
-- 0x262 at a unit's create).
--
-- 0 shows none, and every character that exists has none until it picks one. The id is the 14
-- bits the create message gives it, so a value above 16383 or below 0 is refused by the one named
-- check the statement (save_shown_title.sql) can break, answered back as a refusal. Whether the
-- character owns the title is not decided here: the choice is judged before it is saved.
alter table character add column shown_title_id integer not null default 0;

alter table character
  add constraint character_shown_title_id_fits_14_bits
    check (shown_title_id between 0 and 16383);

comment on column character.shown_title_id is 'The CharacterTitle row the character shows on its name line, as the client''s table numbers it; 0 while it shows none.';
