-- Moves every item of the character `$1` at location 10 into its account's realm bank, under
-- its guid, and returns the guid of each. The realm bank keeps no refund.
with returned as (
  delete from character_item
  where character_id = $1
    and location = 10
  returning item_guid, item2_id, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost
)
insert into realm_bank_item (item_guid, account_id, item2_id, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, durability_lost)
select
  returned.item_guid, character.account_id, returned.item2_id, returned.bag_index,
  returned.stack_count, returned.random_stats, returned.charges, returned.item_flags,
  returned.expires_at_unix_ms, returned.durability_lost
from returned
join character on character.character_id = $1
returning item_guid;
