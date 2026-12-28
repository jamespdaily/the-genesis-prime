-- The bank tab `$2` of the guild `$1` is named `$3`.
update "character".guild_bank_tab
set name = $3
where guild_id = $1 and tab = $2;
