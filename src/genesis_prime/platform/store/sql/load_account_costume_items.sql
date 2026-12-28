-- The Item2 ids of the looks the account `$1` has unlocked, in ascending id.
select item2_id
from account_costume_item
where account_id = $1
order by item2_id;
