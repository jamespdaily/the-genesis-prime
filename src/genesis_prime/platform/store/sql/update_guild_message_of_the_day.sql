-- The guild `$1` takes the message of the day `$2`.
update "character".guild
set message_of_the_day = $2
where guild_id = $1;
