-- Takes the character's row lock until the transaction ends, so the joins of one character to
-- custom chat channels run one after another and the count of its channels that the join
-- statement reads (join_or_create_chat_channel.sql) is the count after the join before it. The
-- lock is `no key update`, which the insert of the member row (its foreign key check takes
-- `for key share`) does not wait for. No row means no such character, which the join's insert
-- then refuses by the foreign key's name, so the answer of this statement is not read.
select character_id
from character
where character_id = $1
for no key update;
