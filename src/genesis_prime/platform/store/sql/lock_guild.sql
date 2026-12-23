-- Takes the row lock of the guild `$1` until the transaction ends, so the changes of one guild
-- run one after another. No row means there is no such guild.
select guild_id
from "character".guild
where guild_id = $1
for update;
