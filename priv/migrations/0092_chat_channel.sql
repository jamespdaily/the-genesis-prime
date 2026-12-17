-- The custom chat channels players make and join, and who is in each.
--
-- A channel is found by its name as the player typed it, whatever the case: the unique index is
-- on the same fold as the one on the character's name, so "Guild" and "gUILD" are one
-- channel and the first spelling is the one stored and shown. The 1 to 32 limits of the name and
-- the password are a backstop this project chose; the client states none. A password is empty
-- (null) for an open channel.
--
-- A member row is the player's place in a channel and outlives their logins. The channel has at
-- most one owner (the partial unique index), and an owner is never also a moderator. When a
-- member row goes (the player leaves, is kicked or is deleted), the trigger below keeps the
-- channel whole: it passes ownership to a moderator, else the member who joined first (the
-- lowest character id on a tie), and deletes a channel left with no member, so the name is
-- free again. It decides on the rows as they stand, so each request that removes a member row
-- holds the channel's row lock first (the store's worker: lock_chat_channel.sql for a leave, a
-- kick or a pass, lock_character_chat_channels.sql for a character's delete); a request that
-- cannot hold it, such as a delete run by hand in a console, can leave a channel with no member.
create table "character".character_chat_channel (
  channel_id bigint generated always as identity,
  name text not null,
  password text,
  created_at timestamptz not null default now(),
  constraint character_chat_channel_pkey primary key (channel_id),
  constraint character_chat_channel_name_fits
    check (char_length(name) between 1 and 32),
  constraint character_chat_channel_password_fits
    check (password is null or char_length(password) between 1 and 32)
);
create unique index character_chat_channel_name_unique
  on "character".character_chat_channel (lower(name collate "und-x-icu"));
comment on table "character".character_chat_channel is 'A custom chat channel: its name as first typed and its password, if it has one.';
comment on column "character".character_chat_channel.channel_id is 'The channel''s key in every later message about it, never made twice.';
comment on column "character".character_chat_channel.name is 'The name as the first member typed it; the channel is found by it whatever the case.';
comment on column "character".character_chat_channel.password is 'The password a player must give to join; null for an open channel.';
comment on column "character".character_chat_channel.created_at is 'When the channel was made.';

create table "character".character_chat_member (
  channel_id bigint not null,
  character_id bigint not null,
  is_owner boolean not null default false,
  is_moderator boolean not null default false,
  is_muted boolean not null default false,
  joined_at timestamptz not null default now(),
  constraint character_chat_member_pkey primary key (channel_id, character_id),
  constraint character_chat_member_channel_exists
    foreign key (channel_id) references "character".character_chat_channel (channel_id) on delete cascade,
  constraint character_chat_member_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_chat_member_owner_is_not_moderator
    check (not (is_owner and is_moderator))
);
create unique index character_chat_member_one_owner
  on "character".character_chat_member (channel_id) where is_owner;
create index character_chat_member_by_character
  on "character".character_chat_member (character_id, joined_at, channel_id);
comment on table "character".character_chat_member is 'A character''s place in a custom chat channel, kept across logins.';
comment on column "character".character_chat_member.channel_id is 'The channel the character is in; the place goes with the channel.';
comment on column "character".character_chat_member.character_id is 'The character in the channel; the place goes with the character.';
comment on column "character".character_chat_member.is_owner is 'Whether the character owns the channel; at most one member does.';
comment on column "character".character_chat_member.is_moderator is 'Whether the owner made the character a moderator; never true for the owner.';
comment on column "character".character_chat_member.is_muted is 'Whether the character may not send lines in the channel.';
comment on column "character".character_chat_member.joined_at is 'When the character joined; it orders the members and picks the next owner.';

-- Keeps a channel whole when a member row goes: a channel with no member is deleted, and a
-- channel whose owner went passes ownership to a moderator, else the earliest joined member,
-- the lowest character id on a tie. A channel that is itself being deleted is left alone.
create function "character".character_chat_member_left() returns trigger
language plpgsql as $$
declare
  successor bigint;
begin
  if not exists (
    select 1 from "character".character_chat_channel
    where channel_id = old.channel_id
  ) then
    return null;
  end if;
  select member.character_id into successor
  from "character".character_chat_member as member
  where member.channel_id = old.channel_id
  order by member.is_moderator desc, member.joined_at, member.character_id
  limit 1;
  if successor is null then
    delete from "character".character_chat_channel where channel_id = old.channel_id;
  elsif old.is_owner then
    update "character".character_chat_member
    set is_owner = true, is_moderator = false
    where channel_id = old.channel_id and character_id = successor;
  end if;
  return null;
end
$$;
comment on function "character".character_chat_member_left() is 'Passes a channel''s ownership on and deletes an empty channel when a member row goes.';
create trigger character_chat_member_left
  after delete on "character".character_chat_member
  for each row execute function "character".character_chat_member_left();
