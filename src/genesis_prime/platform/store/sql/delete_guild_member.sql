-- Removes the character `$2` from the guild `$1`.
delete from "character".guild_member
where guild_id = $1 and character_id = $2;
