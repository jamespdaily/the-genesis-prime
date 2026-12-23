-- The members of the guild `$1`, in the order of their character ids.
select
  member.character_id,
  member.rank_index,
  character.name,
  character.gender,
  character.class_id,
  character.path,
  character.level,
  (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms,
  member.note
from "character".guild_member as member
join character on character.character_id = member.character_id
where member.guild_id = $1
order by member.character_id;
