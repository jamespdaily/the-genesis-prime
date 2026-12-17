-- The character `$1` makes the change `$4` to the channel `$2`. `$4` is the number of the client's
-- ChatChannelAction (client-facts.toml, "lua.ChatSystemLib.ChatChannelAction"):
--   1 PassOwner       the asker's owner flag is cleared: the first half of passing ownership,
--                     which promote_chat_owner.sql finishes in the same transaction (the channel
--                     has at most one owner, by a unique index that is not deferred, so the two
--                     changes are two statements, this one first);
--   2 AddModerator    the member `$3` becomes a moderator;
--   3 RemoveModerator the member `$3` stops being one;
--   4 Muted           the member `$3` may not send lines;
--   5 Unmuted         the member `$3` may send lines again;
--   6 Kicked          the member `$3`'s row is deleted, and the table's trigger passes ownership
--                     on if the member owned the channel and deletes the channel if it has no
--                     member left;
--   8 AddPassword     the channel's password becomes `$5`, or none if `$5` is empty;
--   9 RemovePassword  the channel has no password.
-- `$3` is the member changed by 1 to 6 and is not read by 8 and 9, and `$5` is read only by 8.
-- The checks are in this order, and the first that fails gives the result and changes nothing:
--   1   the channel does not exist;
--   14  the asker is not in the channel;
--   3   the asker may not do it: only the owner does 1, 2, 3, 8 and 9, and the owner or a
--       moderator does 4, 5 and 6 (a rule taken from bezgelor's chat core, which the client does
--       not state: its senders' local checks are unread; a moderator may therefore mute or kick
--       the owner, and only the owner sets the password);
--   20  1 to 6: the asker and the member are one character;
--   14  1 to 6: the member is not in the channel.
-- The result is 0 when the change was made; the numbers are those of the client's results. A
-- password the table refuses raises its constraint, which rolls the transaction back and leaves
-- the old password.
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
    when $4 in (1, 2, 3, 8, 9) and not (select is_owner from asker) then 3
    when $4 in (4, 5, 6) and not (select is_owner or is_moderator from asker) then 3
    when $4 in (1, 2, 3, 4, 5, 6) and $1 = $3 then 20
    when $4 in (1, 2, 3, 4, 5, 6) and not exists (
      select 1 from character_chat_member where channel_id = $2 and character_id = $3
    ) then 14
    else 0
  end as result
),
demoted as (
  update character_chat_member
  set is_owner = false
  where channel_id = $2 and character_id = $1
    and $4 = 1 and (select result from decided) = 0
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
),
kicked as (
  delete from character_chat_member
  where channel_id = $2 and character_id = $3
    and $4 = 6 and (select result from decided) = 0
  returning 1
),
passworded as (
  update character_chat_channel
  set password = case when $4 = 8 then nullif($5::text, '') else null end
  where channel_id = $2
    and $4 in (8, 9) and (select result from decided) = 0
  returning 1
)
select (select result from decided)::int as result;
