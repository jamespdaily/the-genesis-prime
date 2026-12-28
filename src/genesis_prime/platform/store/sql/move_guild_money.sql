-- The money in the bank of the guild `$1` moves by `$2` credits, below 0 taking out; the
-- column's check refuses a sum below 0. It returns the money left.
update "character".guild
set bank_money = bank_money + $2
where guild_id = $1
returning bank_money;
