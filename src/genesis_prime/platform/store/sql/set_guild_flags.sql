-- The flags word of the guild `$1` becomes `$2`.
update "character".guild
set flags = $2
where guild_id = $1
returning flags;
