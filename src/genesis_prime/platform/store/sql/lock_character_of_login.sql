-- Takes the row lock of the character `$1` of the account `$2` until the transaction ends,
-- while its login is the one of the session epoch `$3`. No row means it is not.
select character_id
from character
where character_id = $1 and account_id = $2 and session_epoch = $3
for no key update;
