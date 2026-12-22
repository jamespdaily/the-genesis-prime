-- Takes the account `$1`'s row lock until the transaction ends, before
-- borrow_realm_bank_items.sql: another character of the account then reads its realm bank only
-- before or after the whole of this transaction, never while the rows are borrowed.
select account_id
from account
where account_id = $1
for no key update;
