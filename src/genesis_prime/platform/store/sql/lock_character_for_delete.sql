-- Takes the row lock of the character `$1` of the account `$2` for its deletion, until the
-- transaction ends. No row means the account has no such character, and nothing may follow.
--
-- The lock is `for update`, which waits for every transaction that has made a row naming the
-- character (a foreign key's check holds `for key share`) and stops the next one. So the statements
-- after it read each mail sent to the character, and none comes later: with the lock of
-- lock_character_for_save.sql, a mail not yet committed was missed, and its goods were left with
-- neither a recipient nor a sender when both were deleted.
select character_id
from character
where character_id = $1 and account_id = $2
for update;
