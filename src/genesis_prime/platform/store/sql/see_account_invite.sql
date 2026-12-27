-- Marks the invite `$4` that the account `$5` sent the account `$2` as seen, only while the
-- character `$1` is the account `$2`'s and at the login `$3`. `held` is 0 when the login has
-- moved on, and then nothing changed.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
marked as (
  update account_friend_invite
  set seen = true
  where invite_id = $4
    and invitee_account_id = $2
    and inviter_account_id = $5
    and exists (select 1 from held)
)
select count(*)::int as held
from held;
