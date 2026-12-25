-- The character `$1` joins the custom chat channel named `$2`, or makes it and owns it when no
-- channel has the name. The channel is found by the name whatever the case. `$3` is the
-- password the character gave, empty for none; `$4` is the most channels a character may be in;
-- `$5` is the number the character asks to speak with, 0 for none.
-- The checks are in this order (bezgelor's chat core is the lead; the client does not state it),
-- and the first that fails gives the result and changes nothing:
--   23  the character is in `$4` channels already, whether or not the channel exists;
--   12  the channel exists and the character is in it, whatever password it gave;
--   2   the channel has a password and the one given is another (the empty one is none).
-- The result is 0 when the character joined or made the channel. A new channel stores `$2` as
-- given and its password, null when empty; a joined one keeps its first spelling.
-- The member gets the number `$5` when it is from 1 to 99 and none of the character's channels
-- has it, and the lowest of 1 to 99 that none has otherwise. It keeps it while it is a member.
-- The row says the result, the channel's id (0 when the result is not 0), its stored name,
-- whether the character is its owner and the member's number (0 when the result is not 0).
-- A character that does not exist, or a name or password the table refuses, raises its
-- constraint, which rolls the transaction back, so no channel is left without a member.
--
-- The statement runs after lock_character_for_chat.sql and lock_chat_name.sql in one
-- transaction, and takes the found channel's row lock, so it follows any leave of that channel.
with mine as (
  select count(*) as places
  from character_chat_member
  where character_id = $1
),
existing as (
  select channel_id, name, password
  from character_chat_channel
  where lower(name collate "und-x-icu") = lower($2::text collate "und-x-icu")
  for no key update
),
decided as (
  select case
    when (select places from mine) >= $4 then 23
    when not exists (select 1 from existing) then 0
    when exists (
      select 1
      from character_chat_member as member
      join existing on existing.channel_id = member.channel_id
      where member.character_id = $1
    ) then 12
    when (select password from existing) is not null
      and (select password from existing) is distinct from nullif($3::text, '') then 2
    else 0
  end as result
),
created as (
  insert into character_chat_channel (name, password)
  select $2::text, nullif($3::text, '')
  from decided
  where decided.result = 0 and not exists (select 1 from existing)
  returning channel_id, name
),
target as (
  select channel_id, name from created
  union all
  select channel_id, name from existing
  where (select result from decided) = 0
),
numbered as (
  select coalesce(
    (
      select $5::bigint
      where false and $5::bigint between 1 and 99
        and not exists (
          select 1 from character_chat_member where character_id = $1 and slot = $5::bigint
        )
    ),
    (
      select min(free.slot)
      from generate_series(1, 99) as free (slot)
      where not exists (
        select 1 from character_chat_member as member
        where member.character_id = $1 and member.slot = free.slot
      )
    )
  )::smallint as slot
),
joined as (
  insert into character_chat_member (channel_id, character_id, is_owner, slot)
  select target.channel_id, $1, exists (select 1 from created), numbered.slot
  from target
  cross join numbered
  returning is_owner, slot
)
select
  (select result from decided)::int as result,
  coalesce((select channel_id from target), 0)::bigint as channel_id,
  coalesce((select name from target), '')::text as name,
  coalesce((select is_owner from joined), false) as is_owner,
  coalesce((select slot from joined), 0)::int as slot;
