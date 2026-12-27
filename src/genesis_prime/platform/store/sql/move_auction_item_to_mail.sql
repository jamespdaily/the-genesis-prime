-- The auction `$1` is deleted and its item becomes the one item of the mail `$2`, under its
-- guid and with its own random-stat word, charges, flags and lost durability.
with ended as (
  delete from market_auction
  where auction_id = $1
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost)
select item_guid, $2, 0, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
from ended
returning item_guid;
