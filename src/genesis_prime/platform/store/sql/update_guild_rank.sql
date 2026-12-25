-- The rank `$2` of the guild `$1` takes the name `$3` and the permission word `$4`.
update "character".guild_rank
set name = $3, permissions = $4
where guild_id = $1 and rank_index = $2;
