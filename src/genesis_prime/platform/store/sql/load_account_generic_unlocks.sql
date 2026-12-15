-- The unlock entries an account holds (GenericUnlockEntry ids), in id order. An account that
-- unlocked nothing has none.
select generic_unlock_entry_id
from account_generic_unlock
where account_id = $1
order by generic_unlock_entry_id;
