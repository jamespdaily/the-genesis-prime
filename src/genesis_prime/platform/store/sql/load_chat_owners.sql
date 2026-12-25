-- The owner of each of the channels `$1`, with its character's name and its flags. A channel
-- that does not exist has no row.
select
  member.channel_id,
  member.character_id,
  character.name,
  member.is_moderator,
  member.is_muted
from character_chat_member as member
join character on character.character_id = member.character_id
where member.channel_id = any($1::bigint[]) and member.is_owner
order by member.channel_id;
