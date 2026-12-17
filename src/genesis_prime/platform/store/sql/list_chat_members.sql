-- The members of the channel `$1` with their character's name and their flags, in the order they
-- joined (the character's id on a tie). A channel that does not exist has no rows.
select
  member.character_id,
  character.name,
  member.is_owner,
  member.is_moderator,
  member.is_muted
from character_chat_member as member
join character on character.character_id = member.character_id
where member.channel_id = $1
order by member.joined_at, member.character_id;
