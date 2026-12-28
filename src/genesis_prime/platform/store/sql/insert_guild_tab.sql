-- The guild `$1` has bought the bank tab `$2`, which has no name yet.
insert into "character".guild_bank_tab (guild_id, tab)
values ($1, $2);
