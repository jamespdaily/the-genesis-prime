-- How many members the guild `$1` has.
select count(*) as member_count
from "character".guild_member
where guild_id = $1;
