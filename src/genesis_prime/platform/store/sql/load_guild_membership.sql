-- The character `$1`'s rank in the guild `$2` and the rank's permission word; no row when it
-- is no member of it.
select member.guild_id, member.rank_index, rank.permissions
from "character".guild_member as member
join "character".guild_rank as rank
  on rank.guild_id = member.guild_id and rank.rank_index = member.rank_index
where member.character_id = $1 and member.guild_id = $2;
