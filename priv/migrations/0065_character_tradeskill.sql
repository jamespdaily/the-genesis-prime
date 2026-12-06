-- The tradeskills a character knows, one row for each. A character that never learned a
-- tradeskill has no row for it.
--
-- The checks name the limits of the values: a tradeskill id is above 0, and the experience is one
-- 32-bit word. Whether a tradeskill exists is not decided here, and the tier is not stored: it
-- follows from the experience.
create table character_tradeskill (
  character_id bigint not null,
  tradeskill_id integer not null,
  experience bigint not null,
  active boolean not null,
  constraint character_tradeskill_pkey primary key (character_id, tradeskill_id),
  constraint character_tradeskill_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_tradeskill_id_is_positive
    check (tradeskill_id > 0),
  constraint character_tradeskill_experience_in_range
    check (experience between 0 and 4294967295)
);
comment on table character_tradeskill is 'The tradeskills a character knows, one row for each; active is false for a tradeskill it dropped.';
comment on column character_tradeskill.tradeskill_id is 'The Tradeskill row, as the client''s table numbers it; whether a tradeskill exists is not decided here.';
comment on column character_tradeskill.experience is 'The experience in the tradeskill, one 32-bit word as the client reads it; the tier follows from it and is not stored.';
comment on column character_tradeskill.active is 'True while the character practises the tradeskill, false after it dropped it.';
