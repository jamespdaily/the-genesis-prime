-- The guild `$1` has the perk `$2`.
insert into "character".guild_perk (guild_id, perk_id)
values ($1, $2);
