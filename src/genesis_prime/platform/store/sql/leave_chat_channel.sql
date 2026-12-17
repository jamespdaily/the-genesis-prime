-- The character `$2` leaves the channel `$1`: its member row is deleted. The table's trigger then
-- passes ownership on if the character owned the channel and deletes the channel if it has no
-- member left. The result is 0 when the row was deleted, 14 when the channel exists and the
-- character is not in it, and 1 when the channel does not exist; they are the numbers of the
-- client's results.
--
-- The statement runs after lock_chat_channel.sql in one transaction.
with left_it as (
  delete from character_chat_member
  where channel_id = $1 and character_id = $2
  returning 1
)
select (
  case
    when exists (select 1 from left_it) then 0
    when exists (select 1 from character_chat_channel where channel_id = $1) then 14
    else 1
  end
)::int as result;
