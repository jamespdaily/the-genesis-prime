-- A character's entries about other characters, one row each: the owner, the character the entry
-- is about, and the kind of entry (friend, ignore or rival).
--
-- `friendship_id` is the entry's key for every later message about it (0x1405dfab0.fields): the
-- database makes it when the row is inserted and never makes it again, so a removed entry's id is
-- not met again. The client shows an id below 2^48 as a temporary entry (0x1405dab80), so the
-- identity starts at 2^48 and the check refuses a lower id.
--
-- The kind is the client's own set: 0 Friend, 1 Ignore, 3 Rival and 4 Friend and Rival together
-- (lua.FriendshipLib.CharacterFriendshipType and 0x1405dab80). Whether a kind may be added is a
-- rule of the game, not of the table. There is no realm column: the server has one realm, and the
-- list sends the realm the chat speaker carries. The note is the text the client shows next to
-- the entry; it may be empty, and the client's text rule FriendshipNote (0x1403e0b60.rule_12)
-- allows at most 32 characters and no line break.
create table character_friendship (
  friendship_id bigint generated always as identity (start with 281474976710656 minvalue 281474976710656),
  character_id bigint not null,
  other_character_id bigint not null,
  friendship_type smallint not null,
  note text not null default '',
  constraint character_friendship_pkey primary key (friendship_id),
  constraint character_friendship_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_friendship_other_character_exists
    foreign key (other_character_id) references character (character_id) on delete cascade,
  constraint character_friendship_one_per_pair
    unique (character_id, other_character_id),
  constraint character_friendship_id_is_not_temporary
    check (friendship_id >= 281474976710656),
  constraint character_friendship_type_is_named_by_the_client
    check (friendship_type in (0, 1, 3, 4)),
  constraint character_friendship_not_self
    check (character_id <> other_character_id),
  constraint character_friendship_note_fits_the_client
    check (char_length(note) <= 32 and note !~ '[\r\n]')
);
create index character_friendship_other_character_id on character_friendship (other_character_id);
comment on table character_friendship is 'A character''s entries about other characters (friend, ignore, rival), one row for each pair.';
comment on column character_friendship.friendship_id is 'The entry''s key in every later message about it, never made twice; at least 2^48, since the client shows a lower id as temporary.';
comment on column character_friendship.character_id is 'The character that owns the entry.';
comment on column character_friendship.other_character_id is 'The character the entry is about; the entry goes with it when that character is deleted.';
comment on column character_friendship.friendship_type is 'The client''s kind: 0 Friend, 1 Ignore, 3 Rival, 4 Friend and Rival together.';
comment on column character_friendship.note is 'The text the client shows next to the entry; empty when there is none, at most 32 characters, no line break.';
