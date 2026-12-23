-- Removes the guild `$1` and, by their foreign keys, its ranks and members.
delete from "character".guild
where guild_id = $1;
