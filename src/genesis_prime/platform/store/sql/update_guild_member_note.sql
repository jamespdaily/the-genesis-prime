-- The character `$2` of the guild `$1` takes the note `$3`.
update "character".guild_member
set note = $3
where guild_id = $1 and character_id = $2;
