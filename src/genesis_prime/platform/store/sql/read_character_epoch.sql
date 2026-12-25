-- The `session_epoch` the character `$1` of the account `$2` holds: the login that is its
-- current one. A plain read by primary key that changes nothing; a save that reads it after
-- lock_character_for_save.sql in one transaction reads the epoch that statement waited for. No row
-- means no such character for the account.
select session_epoch
from character
where character_id = $1 and account_id = $2;
