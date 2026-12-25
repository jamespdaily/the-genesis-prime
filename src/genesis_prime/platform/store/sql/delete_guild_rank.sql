-- Removes the rank `$2` of the guild `$1`.
delete from "character".guild_rank
where guild_id = $1 and rank_index = $2;
