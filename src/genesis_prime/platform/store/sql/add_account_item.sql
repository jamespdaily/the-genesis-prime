-- A new entry of the AccountItem `$2` in the inventory of the account `$1`. It returns the
-- entry's id.
insert into account_item (account_id, account_item_id)
values ($1, $2)
returning account_item_row_id;
