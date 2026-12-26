-- The items held by the characters of the accounts with these login names, in
-- the order of their guids, with every column the fixture of a recorded session
-- keeps (genesis_prime/platform/recording/fixture): the guid, the character that
-- holds it, the item's id, its place, its stack count, its random-stat word and its
-- charges (null for a row saved before the column existed), its flags byte and the Unix
-- milliseconds it runs out (null for an item that does not), and the three columns of its
-- refund (all null for a stack with no refund), and the points of durability it has lost.
select
  item_guid,
  character_id,
  item2_id,
  location::int as location,
  bag_index,
  stack_count,
  random_stats,
  charges,
  item_flags::int as item_flags,
  expires_at_unix_ms,
  refund_until_unix_ms,
  refund_unit_price,
  refund_currency_type_id,
  durability_lost::int as durability_lost
from character_item
where character_id in (
  select character_id
  from character
  where account_id in (
    select account_id from account where login_name = any($1)
  )
)
order by item_guid;
