-- The order `$1` is deleted when it is the character `$2`'s, for the commodity `$3`, and a buy
-- order when `$4`; it returns what the order held. No row means no such order.
delete from market_order
where order_id = $1 and owner_id = $2 and item2_id = $3 and is_buy = $4
returning
  count_left,
  price_per_unit,
  stack_size,
  charges,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms;
