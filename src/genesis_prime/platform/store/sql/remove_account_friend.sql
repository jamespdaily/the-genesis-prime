-- Removes both rows of the friendship of the account `$2` with the account `$5`, only while the
-- character `$1` is the account `$2`'s and at the login `$3`, and the account's own row of the
-- pair has the friendship id `$4`. `removed` says that it had, and `other_names` are then the
-- names of the other account's characters. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql in one transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
own as (
  select 1 as one
  from account_friendship
  where friendship_id = $4
    and account_id = $2
    and friend_account_id = $5
    and exists (select 1 from held)
),
gone as (
  delete from account_friendship
  where exists (select 1 from own)
    and (
      (account_id = $2 and friend_account_id = $5)
      or (account_id = $5 and friend_account_id = $2)
    )
)
select
  exists (select 1 from own) as removed,
  array(
    select name from character
    where account_id = $5 and exists (select 1 from own)
    order by character_id
  ) as other_names
from held;
