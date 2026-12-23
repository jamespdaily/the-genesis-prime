-- The entitlements the account `$1` has a stored count of, one row each, in id order. They
-- belong to the account, so every character of it reads the same.
select
  entitlement_id,
  entitlement_count
from account_entitlement
where account_id = $1
order by entitlement_id;
