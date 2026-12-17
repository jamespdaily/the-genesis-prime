-- The character `$1` sets the password of the channel `$2` to `$3`; the empty one removes it. The
-- checks are in this order, and the first that fails gives the result and changes nothing:
--   1   the channel does not exist;
--   14  the asker is not in the channel;
--   3   the asker is not its owner.
-- The result is 0 when the password was set; the numbers are those of the client's results. A
-- password the table refuses raises its constraint, which rolls the transaction back and leaves
-- the old password.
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
    else 0
  end as result
),
changed as (
  update character_chat_channel
  set password = nullif($3::text, '')
  where channel_id = $2 and (select result from decided) = 0
  returning 1
)
select (select result from decided)::int as result;
