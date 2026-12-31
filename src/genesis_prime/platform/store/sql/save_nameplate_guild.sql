-- The guild or circle the character picked for its nameplate, set only while the character `$1`
-- is the account `$2`'s and at the login `$3` (its `session_epoch`). The row it returns says how
-- many characters the statement changed (`held`, 0 or 1).
with stored as (
  update character
  set nameplate_guild_id = $4
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from stored;
