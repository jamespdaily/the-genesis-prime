-- Takes the account's row lock until the transaction ends, so the takes of one account's
-- characters run one after another and the statement after it reads the entries the one before
-- it left. The lock is `no key update`, which another transaction's insert of a row that names
-- the account does not wait for (its foreign key check takes `for key share`): with
-- `for update`, a take holding it could wait on such an insert's row while that insert waited
-- for the take. No row means no such account.
--
-- It runs after lock_character_for_save.sql in the same transaction.
select account_id
from account
where account_id = $1
for no key update;
