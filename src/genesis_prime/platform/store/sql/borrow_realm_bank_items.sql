-- Moves the realm bank of the account `$2` into the items of its character `$1`, each at
-- location 10 and its realm bank slot, and returns the guid of each. It runs in a transaction
-- after lock_account_no_key.sql and before the item statements, so that each of them
-- reads and writes both banks' items in one table; return_realm_bank_items.sql ends every
-- such transaction and moves them back.
with borrowed as (
  delete from realm_bank_item as realm
  using character
  where character.character_id = $1
    and character.account_id = $2
    and realm.account_id = $2
  returning
    realm.item_guid, realm.item2_id, realm.bag_index, realm.stack_count, realm.random_stats,
    realm.charges, realm.item_flags, realm.expires_at_unix_ms,
    realm.durability_lost
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost)
overriding system value
select item_guid, $1, item2_id, 10, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost
from borrowed
returning item_guid;
