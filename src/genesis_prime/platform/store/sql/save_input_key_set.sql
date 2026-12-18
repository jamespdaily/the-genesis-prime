-- The kind of key set the character `$1` of the account `$2` uses is set to `$4` (3 the account's,
-- 4 its own). It changes only while the character is still held by the login that asks, that is
-- while its `session_epoch` ($3) is still the one that login was told (load_character.sql). The
-- same kind saved again leaves the row as it is and is held all the same. A refusing check of the
-- table (character_input_key_set_is_3_or_4) raises, which rolls the transaction back.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with written as (
  update character
  set input_key_set = $4::int
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from written;
