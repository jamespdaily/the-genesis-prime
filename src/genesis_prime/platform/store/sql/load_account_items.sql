-- The entries of the account `$1`'s inventory, one row each, in entry id order. They belong to
-- the account, so every character of it reads the same.
select
  account_item_row_id,
  account_item_id
from account_item
where account_id = $1
order by account_item_row_id;
