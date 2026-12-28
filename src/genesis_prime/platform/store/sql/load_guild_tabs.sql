-- The bank tabs each of the guilds `$1` has bought, in the order of their numbers.
select guild_id, tab, name
from "character".guild_bank_tab
where guild_id = any($1::bigint[])
order by guild_id, tab;
