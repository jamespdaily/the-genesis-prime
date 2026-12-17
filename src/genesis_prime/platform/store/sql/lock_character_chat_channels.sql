-- Takes the row lock of each custom chat channel the account's character `$1` is in, lowest
-- channel id first, until the transaction ends, so the delete of the character that follows
-- (delete_character.sql) removes its member rows with no leave, kick, pass or join of those
-- channels in flight, and the trigger that keeps a channel whole decides on rows nothing is
-- changing. Every other request that changes member rows takes the one channel's lock; a
-- request that takes several takes them in this order, so none waits in a cycle. The lock is
-- `no key update`, as lock_chat_channel.sql's is. A character the account does not have locks
-- nothing, so another account's character, which a modified client could name, costs its
-- channels nothing.
select channel.channel_id
from character_chat_channel as channel
where channel.channel_id in (
  select member.channel_id
  from character_chat_member as member
  join character on character.character_id = member.character_id
  where member.character_id = $1 and character.account_id = $2
)
order by channel.channel_id
for no key update of channel;
