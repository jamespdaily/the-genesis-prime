-- The guild of each of the characters `$1` that is in one, with the character's own member
-- record and what its row says of it, and the guild's member count.
select
  member.character_id,
  guild.guild_id,
  guild.name as guild_name,
  guild.message_of_the_day,
  guild.info_message,
  (extract(epoch from guild.created_at) * 1000)::bigint as created_ms,
  (
    select count(*)
    from "character".guild_member as other
    where other.guild_id = guild.guild_id
  ) as member_count,
  member.rank_index,
  character.name,
  character.gender,
  character.class_id,
  character.path,
  character.level,
  (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms,
  member.note
from "character".guild_member as member
join "character".guild as guild on guild.guild_id = member.guild_id
join character on character.character_id = member.character_id
where member.character_id = any($1::bigint[]);
