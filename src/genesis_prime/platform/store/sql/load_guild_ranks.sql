-- The ranks of the guilds `$1`, in the order of each guild's ranks.
select guild_id, rank_index, name, permissions
from "character".guild_rank
where guild_id = any($1::bigint[])
order by guild_id, rank_index;
