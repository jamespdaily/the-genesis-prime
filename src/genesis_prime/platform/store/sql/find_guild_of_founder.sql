-- The guild of the guild type the character `$1` is in, if any.
select guild_id
from "character".guild_member
where character_id = $1 and guild_type = 1;
