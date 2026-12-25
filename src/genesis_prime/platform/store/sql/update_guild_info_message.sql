-- The guild `$1` takes the info text `$2`.
update "character".guild
set info_message = $2
where guild_id = $1;
