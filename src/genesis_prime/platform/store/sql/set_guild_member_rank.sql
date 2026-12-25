-- The character `$2` of the guild `$1` takes the rank `$3`.
update "character".guild_member
set rank_index = $3
where guild_id = $1 and character_id = $2;
