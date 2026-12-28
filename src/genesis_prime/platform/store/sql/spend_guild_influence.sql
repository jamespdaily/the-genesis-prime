-- The guild `$1` spends `$2` of its influence; the column's check refuses a sum below 0. It
-- returns what is left and what the guild has had of today's (UTC) bonus pool.
update "character".guild
set influence = influence - $2
where guild_id = $1
returning
  influence,
  coalesce(
    case when bonus_day = (now() at time zone 'utc')::date then bonus_used end, 0
  ) as bonus_used;
