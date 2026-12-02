-- A character's standing with each faction, one row for each faction it has a standing with. A
-- faction with no row stands at the start value the server reads (0). The standing is a 32-bit
-- float, the form the client holds it and the messages 0x25e and 0x1a5 carry it in, so a row
-- keeps exactly what the client was sent; a turn-in sets it to the total after its gain.
--
-- The checks name what the client has: the 14-bit Faction2 id of both messages (a faction 0 is
-- none) and a finite float. Which factions exist is the client's Faction2 table, which the
-- server's turn-in reads.

create table character_reputation (
  character_id bigint not null,
  faction2_id smallint not null,
  value real not null,
  constraint character_reputation_pkey primary key (character_id, faction2_id),
  constraint character_reputation_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_reputation_faction_fits_14_bits
    check (faction2_id between 1 and 16383),
  constraint character_reputation_value_is_finite
    check (value not in ('NaN', 'Infinity', '-Infinity'))
);

comment on table character_reputation is
  'The standing a character has with each faction it has one with; a faction with no row stands at the start value.';
comment on column character_reputation.faction2_id is
  'The client''s Faction2 id, which the client reads in 14 bits.';
comment on column character_reputation.value is
  'The standing as a 32-bit float, as the client holds it; finite.';
