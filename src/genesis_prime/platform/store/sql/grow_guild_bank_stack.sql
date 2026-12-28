-- Adds `$3` to the stack of the item `$2` in the bank of the guild `$1`.
update "character".guild_bank_item
set stack_count = stack_count + $3
where guild_id = $1 and item_guid = $2
returning item_guid;
