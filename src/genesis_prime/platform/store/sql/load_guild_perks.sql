-- The perks of the guilds `$1`, but for their bank tabs', in the order of guild and perk:
-- `active_until_ms` is when an active one ends, in Unix milliseconds, and 0 for one that is
-- not active now.
select
  guild_id,
  perk_id,
  case
    when active_until > now() then (extract(epoch from active_until) * 1000)::bigint
    else 0
  end as active_until_ms
from "character".guild_perk
where guild_id = any($1::bigint[])
order by guild_id, perk_id;
