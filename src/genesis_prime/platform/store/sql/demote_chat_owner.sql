-- The first half of passing a channel's ownership: the owner `$1` of the channel `$2` stops being
-- its owner, if the member `$3` may take it. The checks are in this order, and the first that
-- fails gives the result and changes nothing:
--   1   the channel does not exist;
--   14  the asker is not in the channel;
--   3   the asker is not its owner;
--   20  the asker and the member are one character;
--   14  the member is not in the channel.
-- The result is 0 when the asker's owner flag was cleared; the numbers are those of the client's
-- results. promote_chat_owner.sql then gives the flag to the member in the same transaction: the
-- channel has at most one owner (the table's unique index, which is not deferred), so the two
-- changes are two statements, this one first.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with asker as (
  select is_owner
  from character_chat_member
  where channel_id = $2 and character_id = $1
),
decided as (
  select case
    when not exists (select 1 from character_chat_channel where channel_id = $2) then 1
    when not exists (select 1 from asker) then 14
    when not (select is_owner from asker) then 3
    when $1 = $3 then 20
    when not exists (
      select 1 from character_chat_member where channel_id = $2 and character_id = $3
    ) then 14
    else 0
  end as result
),
demoted as (
  update character_chat_member
  set is_owner = false
  where channel_id = $2 and character_id = $1 and (select result from decided) = 0
  returning 1
)
select (select result from decided)::int as result;
