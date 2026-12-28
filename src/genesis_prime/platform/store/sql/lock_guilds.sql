-- Takes the row locks of the guilds `$1` in the order of their ids until the transaction ends,
-- and reads each one's influence and what it has had of today's (UTC) bonus pool. `for no key
-- update` lets a row that names a guild be written beside it. A guild that is gone has no row.
select
  guild_id,
  influence,
  coalesce(
    case when bonus_day = (now() at time zone 'utc')::date then bonus_used end, 0
  ) as bonus_used
from "character".guild
where guild_id = any($1::bigint[])
order by guild_id
for no key update;
