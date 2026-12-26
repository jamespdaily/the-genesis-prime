-- A new waiting order of the character `$1` for the commodity `$2`, a buy when `$3`, of `$4`
-- items at `$5` each, whose stacks hold `$6` with `$7` charges, that runs out `$8` seconds
-- after it is posted. It returns the order's id and the moments it was listed and runs out in
-- Unix milliseconds.
insert into market_order (owner_id, item2_id, is_buy, count_left, price_per_unit, stack_size, charges, expires_at)
values ($1, $2, $3, $4, $5, $6, $7, now() + ($8::int * interval '1 second'))
returning
  order_id,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms;
