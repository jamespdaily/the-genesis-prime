-- The title the character `$1` of the account `$2` shows is set to `$4` (0 shows none). It changes
-- only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). The same title
-- saved again leaves the row as it is and is held all the same. A refusing check of the table
-- (character_shown_title_id_fits_14_bits) raises, which rolls the transaction back.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1): held 0 is a
-- character another login holds.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with written as (
  update character
  set shown_title_id = $4::int
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
  returning 1
)
select count(*)::int as held
from written;
