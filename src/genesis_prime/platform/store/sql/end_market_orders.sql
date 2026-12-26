-- The orders of the character `$1` whose time is over, of the commodities `$2`, are deleted; it
-- returns what each held, in ascending id.
with ended as (
  delete from market_order
  where owner_id = $1 and item2_id = any($2::int[]) and expires_at <= now()
  returning order_id, item2_id, is_buy, count_left, price_per_unit, stack_size, charges, listed_at, expires_at
)
select
  order_id,
  item2_id,
  is_buy,
  count_left,
  price_per_unit,
  stack_size,
  charges,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms
from ended
order by order_id;
