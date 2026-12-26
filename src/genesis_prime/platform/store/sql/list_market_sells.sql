-- The first `$2` of the sell orders of the commodity `$1`, the cheapest first and among equal prices the oldest first,
-- of those whose time is not over, each with its owner's name, the moments it was listed and runs
-- out in Unix milliseconds, the milliseconds left, and `orders`, how many such orders there are
-- in all. It changes nothing.
select
  market.order_id,
  market.owner_id,
  character.name,
  market.count_left,
  market.price_per_unit,
  market.charges,
  floor(extract(epoch from market.listed_at) * 1000)::bigint as listed_at_unix_ms,
  floor(extract(epoch from market.expires_at) * 1000)::bigint as expires_at_unix_ms,
  ceil(extract(epoch from market.expires_at - now()) * 1000)::bigint as expires_in_ms,
  (count(*) over ())::int as orders
from market_order as market
join character on character.character_id = market.owner_id
where market.item2_id = $1 and not market.is_buy and market.expires_at > now()
order by market.price_per_unit, market.order_id
limit $2;
