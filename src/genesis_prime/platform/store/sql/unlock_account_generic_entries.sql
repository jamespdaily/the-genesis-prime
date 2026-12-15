-- Gives the account `$1` the unlock entries `$2` (GenericUnlockEntry ids), in the same
-- transaction as the spend of the item that gave them, after the spend statement
-- (spend_character_item.sql or delete_character_item.sql) matched: the caller runs it only then,
-- so the item's change and the unlocks are saved together or not at all. An entry the account
-- holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
-- refuses (account_generic_unlock_entry_is_positive) raises, which rolls the whole transaction
-- back, the spend with it. The rows it returns are the entries it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the spend statement before it has already checked the epoch.
insert into account_generic_unlock (account_id, generic_unlock_entry_id)
select $1, entry
from unnest($2::int[]) as entry
on conflict do nothing
returning generic_unlock_entry_id;
