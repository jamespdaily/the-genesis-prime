-- The banner of the guild `$1` becomes `$2`, twelve numbers.
update "character".guild
set banner = $2
where guild_id = $1;
