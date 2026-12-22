-- Stores the action sets `$2` (0 to 3) as open for the character `$1`, in the same transaction
-- as the spend of the item that opened them, after the spend statement (spend_character_item.sql
-- or delete_character_item.sql) matched: the caller runs it only then, so the item's change and
-- the open set are saved together or not at all. A set the character holds already is kept (on
-- conflict do nothing), so a retry or a second item is safe. A number the table's check refuses
-- (character_action_set_unlock_set_is_one_of_four) raises, which rolls the whole transaction
-- back, the spend with it. The rows it returns are the sets it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the spend statement before it has already checked the epoch.
insert into character_action_set_unlock (character_id, action_set)
select $1, opened
from unnest($2::int[]) as opened
on conflict do nothing
returning action_set;
