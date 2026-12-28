-- The bank tabs the guild `$1` has bought, in the order of their numbers.
select tab, name
from "character".guild_bank_tab
where guild_id = $1
order by tab;
