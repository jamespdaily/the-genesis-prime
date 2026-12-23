-- The member of the guild `$1` whose character has the name `$2`, whatever its case, with its
-- rank there and the rank's permission word.
select member.character_id, member.rank_index, rank.permissions
from "character".guild_member as member
join character on character.character_id = member.character_id
join "character".guild_rank as rank
  on rank.guild_id = member.guild_id and rank.rank_index = member.rank_index
where member.guild_id = $1
  and lower(character.name collate "und-x-icu") = lower($2::text collate "und-x-icu");
