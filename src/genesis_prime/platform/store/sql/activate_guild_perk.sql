-- The perk `$2` of the guild `$1` is active for `$3` milliseconds from now.
update "character".guild_perk
set active_until = now() + $3::bigint * interval '1 millisecond'
where guild_id = $1 and perk_id = $2
returning (extract(epoch from active_until) * 1000)::bigint as active_until_ms;
