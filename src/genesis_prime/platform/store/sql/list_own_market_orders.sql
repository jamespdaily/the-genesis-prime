-- Every waiting order of the character `$1`, in ascending id (the oldest first), those whose
-- time is over among them, each with the moments it was listed and runs out in Unix
-- milliseconds and the milliseconds left, 0 or less for one that ran out. It changes nothing.
select
  order_id,
  item2_id,
  is_buy,
  count_left,
  price_per_unit,
  floor(extract(epoch from listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from expires_at) * 1000)::bigint as expires_at_unix_ms,
  ceil(extract(epoch from expires_at - now()) * 1000)::bigint as expires_in_ms
from market_order
where owner_id = $1
order by order_id;
