-- Takes the row locks of the guilds `$1` in the order of their ids until the transaction ends,
-- and reads each one's influence, what it has had of today's (UTC) bonus pool and the money in its
-- bank. `for no key
-- update` lets a row that names a guild be written beside it. A guild that is gone has no row.
select
  guild_id,
  influence,
  "character".bonus_used_today(bonus_day, bonus_used) as bonus_used,
  bank_money
from "character".guild
where guild_id = any($1::bigint[])
order by guild_id
for no key update;
