-- The character `$1` makes the change `$4` to the channel `$2`. `$3` is the folded name
-- (`name_fold.fold`) of the member an action 1 to 6 changes. `$4` is the number of the client's
-- ChatChannelAction (client-facts.toml, "lua.ChatSystemLib.ChatChannelAction"):
--   1 PassOwner       the asker's owner flag is cleared: the first half of passing ownership,
--                     which promote_chat_owner.sql finishes in the same transaction (the channel
--                     has at most one owner, by a unique index that is not deferred, so the two
--                     changes are two statements, this one first);
--   2 AddModerator    the named member becomes a moderator;
--   3 RemoveModerator the named member stops being one;
--   4 Muted           the named member may not send lines;
--   5 Unmuted         the named member may send lines again;
--   6 Kicked          the named member's row is deleted, and the table's trigger passes ownership
--                     on if the member owned the channel and deletes the channel if it has no
--                     member left;
--   8 AddPassword     the channel's password becomes `$5`, or none if `$5` is empty;
--   9 RemovePassword  the channel has no password.
-- `$3` is not read by 8 and 9, and `$5` is read only by 8. The member is found among the
-- channel's own rows, so a name that is no member's and a name nobody has are one answer; the
-- unique index of the folded name (migration 0005) gives at most one.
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
-- the old password. The row also gives the named member as the change leaves it (a kicked one as
-- it was, and after PassOwner the owner that promote_chat_owner.sql makes it), and whether the
-- asker is muted. These are read only with result 0; without a member they are 0, '' and false.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with asker as (
  select is_owner, is_moderator, is_muted
  from character_chat_member
  where channel_id = $2 and character_id = $1
),
target as (
  select
    member.character_id,
    character.name,
    member.is_owner,
    member.is_moderator,
    member.is_muted
  from character
  join character_chat_member as member
    on member.character_id = character.character_id and member.channel_id = $2
  where lower(character.name collate "und-x-icu") = $3
),
decided as (
  select case
    when not exists (select 1 from character_chat_channel where channel_id = $2) then 1
    when not exists (select 1 from asker) then 14
    when $4 in (1, 2, 3, 8, 9) and not (select is_owner from asker) then 3
    when $4 in (4, 5, 6) and not (select is_owner or is_moderator from asker) then 3
    when $4 in (1, 2, 3, 4, 5, 6)
      and exists (select 1 from target where character_id = $1) then 20
    when $4 in (1, 2, 3, 4, 5, 6) and not exists (select 1 from target) then 14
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
  where channel_id = $2 and character_id = (select character_id from target)
    and $4 in (2, 3) and (select result from decided) = 0
  returning 1
),
muted as (
  update character_chat_member
  set is_muted = ($4 = 4)
  where channel_id = $2 and character_id = (select character_id from target)
    and $4 in (4, 5) and (select result from decided) = 0
  returning 1
),
kicked as (
  delete from character_chat_member
  where channel_id = $2 and character_id = (select character_id from target)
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
select
  (select result from decided)::int as result,
  coalesce((select character_id from target), 0)::bigint as target_id,
  coalesce((select name from target), '')::text as target_name,
  coalesce((select is_owner or $4 = 1 from target), false)::bool as target_is_owner,
  coalesce(
    (select case when $4 in (1, 3) then false when $4 = 2 then true else is_moderator end
     from target),
    false
  )::bool as target_is_moderator,
  coalesce(
    (select case when $4 = 4 then true when $4 = 5 then false else is_muted end from target),
    false
  )::bool as target_is_muted,
  coalesce((select is_muted from asker), false)::bool as asker_is_muted;
