-- Takes the row lock of the guild `$1` until the transaction ends, so the changes of one guild
-- run one after another, and reads the money in its bank, its influence and its flags word. No row means there
-- is no such guild.
select guild_id, bank_money, influence, flags
from "character".guild
where guild_id = $1
for update;
