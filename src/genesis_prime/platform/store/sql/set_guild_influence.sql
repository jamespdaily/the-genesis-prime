-- Each guild of `$1` takes the influence of `$2` and has had `$3` of today's (UTC) bonus pool,
-- the three lists read side by side.
update "character".guild
set
  influence = added.influence,
  bonus_used = added.bonus_used,
  bonus_day = (now() at time zone 'utc')::date
from
  unnest($1::bigint[], $2::integer[], $3::integer[])
    as added (guild_id, influence, bonus_used)
where guild.guild_id = added.guild_id;
