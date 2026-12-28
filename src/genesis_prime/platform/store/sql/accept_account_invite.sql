-- Accepts the invite `$4` that the account `$5` sent the account `$2`, whose acting character
-- `$1` is at the login `$3`, when neither account holds `$6` friends. The invite is deleted and
-- both friendship rows are made from what the delete returned. An invite past its end is
-- deleted alone, and a full list keeps it. `other_names` are the names of the inviting
-- account's characters when the invite is accepted. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql in one transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
asked as (
  select expires_at <= now() as ran_out
  from account_friend_invite
  where invite_id = $4 and invitee_account_id = $2 and inviter_account_id = $5
),
judged as (
  select case
    when not exists (select 1 from asked) then 'missing'
    when (select ran_out from asked) then 'ran_out'
    when (select count(*) from account_friendship where account_id = $2) >= $6
      then 'own_full'
    when (select count(*) from account_friendship where account_id = $5) >= $6
      then 'inviter_full'
    else 'accepted'
  end as verdict
  from held
),
taken as (
  delete from account_friend_invite as invite
  using judged
  where judged.verdict in ('accepted', 'ran_out')
    and invite.invite_id = $4
    and invite.invitee_account_id = $2
    and invite.inviter_account_id = $5
  returning invite.inviter_account_id, invite.invitee_account_id, invite.expires_at
),
made as (
  insert into account_friendship (account_id, friend_account_id)
  select side.account_id, side.friend_account_id
  from taken,
  lateral (
    values
      (taken.invitee_account_id, taken.inviter_account_id),
      (taken.inviter_account_id, taken.invitee_account_id)
  ) as side (account_id, friend_account_id)
  where taken.expires_at > now()
)
select
  judged.verdict,
  array(
    select name from character
    where account_id = $5 and judged.verdict = 'accepted'
    order by character_id
  ) as other_names
from judged;
