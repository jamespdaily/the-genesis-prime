-- The newest 100 purchases of the account `$1` in the item store, the newest first, each with
-- the FILETIME it was made: 100 ns units from 1601, 116444736000000000 of them before 1970.
select
  purchase_id,
  offer_name,
  account_currency_type_id::int as account_currency_type_id,
  price,
  (extract(epoch from purchased_at) * 10000000)::bigint + 116444736000000000 as purchased_at_filetime
from account_purchase
where account_id = $1
order by purchase_id desc
limit 100;
