-- The guild the character `$1` is in, with its rank there and the rank's permission word.
select member.guild_id, member.rank_index, rank.permissions
from "character".guild_member as member
join "character".guild_rank as rank
  on rank.guild_id = member.guild_id and rank.rank_index = member.rank_index
where member.character_id = $1;
