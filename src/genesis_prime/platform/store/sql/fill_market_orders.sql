-- What a post trades with waiting orders: of the orders of the list `$1`, each with the count of
-- the list `$2` at the same position traded, one traded whole is deleted and one traded in part
-- is lowered. It returns how many orders it changed.
with filled as (
  select fill.order_id, fill.traded
  from unnest($1::bigint[], $2::int[]) as fill (order_id, traded)
),
removed as (
  delete from market_order as held
  using filled
  where held.order_id = filled.order_id and held.count_left = filled.traded
  returning held.order_id
),
lowered as (
  update market_order as held
  set count_left = held.count_left - filled.traded
  from filled
  where held.order_id = filled.order_id and held.count_left > filled.traded
  returning held.order_id
)
select ((select count(*) from removed) + (select count(*) from lowered))::int as changed;
