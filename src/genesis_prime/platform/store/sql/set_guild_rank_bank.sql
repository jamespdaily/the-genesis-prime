-- The rank `$2` of the guild `$1` takes its tab rights word `$3`, its daily money limit `$4`
-- and its daily repair limit `$5`.
update "character".guild_rank
set bank_tab_rights = $3, bank_money_limit = $4, bank_repair_limit = $5
where guild_id = $1 and rank_index = $2;
