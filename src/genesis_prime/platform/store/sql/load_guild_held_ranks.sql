-- The rank places that some member of the guild `$1` holds.
select distinct rank_index
from "character".guild_member
where guild_id = $1;
