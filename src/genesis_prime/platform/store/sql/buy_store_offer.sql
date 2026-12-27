-- A purchase of the item store by the account `$1`, all or none, in one statement. `$3` of the
-- account currency `$2` is taken from the account's total, only while the total holds it; then
-- one entry of the account's inventory is made for each AccountItem id of `$4`, in that order,
-- and the purchase of the offer `$5`, named `$6`, is recorded. It returns each new entry's id
-- with its AccountItem id, in id order, and no row when the total is under the price, so that
-- nothing is written.
--
-- It runs after lock_character_of_login.sql and lock_account_no_key.sql in one transaction.
with paid as (
  update account_currency
  set amount = amount - $3::bigint
  where account_id = $1
    and account_currency_type_id = $2::int
    and amount >= $3::bigint
  returning account_id
),
delivered as (
  insert into account_item (account_id, account_item_id)
  select paid.account_id, thing.account_item_id
  from paid, unnest($4::int[]) with ordinality as thing (account_item_id, position)
  order by thing.position
  returning account_item_row_id, account_item_id
),
bought as (
  insert into account_purchase (account_id, offer_id, offer_name, account_currency_type_id, price)
  select paid.account_id, $5::int, $6::text, $2::int, $3::bigint
  from paid
)
select account_item_row_id, account_item_id
from delivered
order by account_item_row_id;
