-- The guild `$1` spends `$2` of its influence; the column's check refuses a sum below 0. It
-- returns what is left and what the guild has had of today's (UTC) bonus pool.
update "character".guild
set influence = influence - $2
where guild_id = $1
returning
  influence,
  "character".bonus_used_today(bonus_day, bonus_used) as bonus_used;
