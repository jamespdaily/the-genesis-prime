-- The members of the channel `$1` with their character's name and their flags, in the order they
-- joined (the character's id on a tie), as the member `$2` asks for them: the first `$3`, and
-- the asker's own row when it joined after those. A channel that does not exist, or that the
-- asker is not in, has no rows.
with first_joined as (
  select character_id
  from character_chat_member
  where channel_id = $1
  order by joined_at, character_id
  limit $3 * 1000
)
select
  member.character_id,
  character.name,
  member.is_owner,
  member.is_moderator,
  member.is_muted
from character_chat_member as member
join character on character.character_id = member.character_id
where member.channel_id = $1
  and exists (
    select 1 from character_chat_member as asker
    where asker.channel_id = $1 and asker.character_id = $2
  )
  and (member.character_id = $2 or member.character_id in (select character_id from first_joined))
order by member.joined_at, member.character_id;
