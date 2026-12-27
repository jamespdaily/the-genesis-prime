-- Takes the row lock of each account of `$1`, lower id first, until the transaction ends, so
-- two writes of one pair of accounts run one after the other whichever way round they name the
-- pair, and the statement after it in the transaction sees what the wait let in. It runs after
-- lock_character_for_save.sql, so a write takes its character, then the accounts: the other
-- writes take a character first and an account's create takes its account alone, so no cycle
-- forms. The lock is `no key update`, which a foreign key check does not wait for.
select account_id
from account
where account_id = any($1::bigint[])
order by account_id
for no key update;
