-- How many guilds of the guild type `$2` the character `$1` is in.
select count(*) as memberships
from "character".guild_member
where character_id = $1 and guild_type = $2;
