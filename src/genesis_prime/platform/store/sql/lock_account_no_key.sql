-- Takes the account `$1`'s row lock until the transaction ends, so what one character of the
-- account does to the account's rows runs before or after the whole of another's, and each
-- statement after it reads what the one before left. A take of an account item runs it after
-- lock_character_for_save.sql and before take_account_item.sql. A realm bank save runs it before
-- borrow_realm_bank_items.sql, so another character never reads the rows while they are borrowed.
-- The lock is `no key update`, which another transaction's insert of a row that names the account
-- does not wait for (its foreign key check takes `for key share`): with `for update`, a holder of
-- the lock could wait on such an insert's row while that insert waited for it. No row means no
-- such account.
select account_id
from account
where account_id = $1
for no key update;
