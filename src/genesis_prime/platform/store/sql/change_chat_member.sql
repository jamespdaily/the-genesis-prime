-- The character `$1` changes the member `$3` of the channel `$2` by the action `$4`: 2 makes a
-- moderator, 3 removes the moderator flag, 4 mutes, 5 lets the member speak again, 6 kicks (the
-- member row is deleted, and the table's trigger passes ownership on if the member owned the
-- channel and deletes the channel if it has no member left). The checks are in this order, and
-- the first that fails gives the result and changes nothing:
--   1   the channel does not exist;
--   14  the asker is not in the channel;
--   3   the asker may not do it: only the owner makes or removes a moderator, and the owner
--       or a moderator mutes, lets speak or kicks;
--   20  the asker and the member are one character;
--   14  the member is not in the channel.
-- The result is 0 when the change was made; the numbers are those of the client's results.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with asker as (
  select is_owner, is_moderator
  from character_chat_member
  where channel_id = $2 and character_id = $1
),
decided as (
  select case
    when not exists (select 1 from character_chat_channel where channel_id = $2) then 1
    when not exists (select 1 from asker) then 14
    when $4 in (2, 3) and not (select is_owner from asker) then 3
    when $4 in (4, 5, 6) and not (select is_owner or is_moderator from asker) then 3
    when $1 = $3 then 20
    when not exists (
      select 1 from character_chat_member where channel_id = $2 and character_id = $3
    ) then 14
    else 0
  end as result
),
kicked as (
  delete from character_chat_member
  where channel_id = $2 and character_id = $3
    and $4 = 6 and (select result from decided) = 0
  returning 1
),
moderated as (
  update character_chat_member
  set is_moderator = ($4 = 2)
  where channel_id = $2 and character_id = $3
    and $4 in (2, 3) and (select result from decided) = 0
  returning 1
),
muted as (
  update character_chat_member
  set is_muted = ($4 = 4)
  where channel_id = $2 and character_id = $3
    and $4 in (4, 5) and (select result from decided) = 0
  returning 1
)
select (select result from decided)::int as result;
