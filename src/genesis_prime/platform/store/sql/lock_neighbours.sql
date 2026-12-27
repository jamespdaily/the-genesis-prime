-- Takes the row lock of each character of `$1`, in ascending id, until the transaction ends, so
-- two writes of one pair of neighbours run one after the other whichever way round they name the
-- pair. The statement after it in the transaction sees what the wait let in. The lock is
-- `no key update`, as in lock_character_for_save.sql, but names no account: a player does not
-- hold the other character's. A character that was deleted gives no row.
select character_id
from character
where character_id = any($1::bigint[])
order by character_id
for no key update;
