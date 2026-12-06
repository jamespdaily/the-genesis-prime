-- The account currencies an account holds, one row each, by AccountCurrencyType id. A currency
-- with no row is 0. The totals belong to the account, so every character of it reads the same.
select
  account_currency_type_id::int as account_currency_type_id,
  amount
from account_currency
where account_id = $1
order by account_currency_type_id;
