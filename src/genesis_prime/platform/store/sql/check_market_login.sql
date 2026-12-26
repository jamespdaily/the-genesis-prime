-- Whether the character `$1` of the account `$2` is still held by the login that asks, that is
-- while its `session_epoch` ($3) is still the one that login was told (load_character.sql). No
-- row means it is not. It runs after lock_character_for_save.sql in one transaction, so it waits
-- for a login that is raising the epoch and then reads the epoch that login stored.
select character_id
from character
where character_id = $1 and account_id = $2 and session_epoch = $3;
