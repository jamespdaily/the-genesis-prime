-- Takes the character's row lock until the transaction ends, so the saves of
-- one character run one after another and the save that follows reads the quest
-- rows the one before it committed (save_place.sql). The statement after it in
-- the transaction takes its snapshot once the lock is held. No row means no such
-- character for the account. The lock is `no key update`, which another
-- transaction's insert of a friendship row naming the character does not wait
-- for (its foreign key check takes `for key share`): with `for update`, an
-- accept holding the lower character's lock and waiting for the higher's made a
-- cycle with that character's own add, and the database refused one of them.
-- It still waits for another `no key update` and for the epoch raise.
select character_id
from character
where character_id = $1 and account_id = $2
for no key update;
