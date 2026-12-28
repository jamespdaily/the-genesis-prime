-- Judges an account friend invite of the account `$2`, acting character `$1` at the login `$3`,
-- to the account `$4` (0 when nobody was found), and stores it when nothing stands against it.
-- `$5` says that the character named refuses friend requests, `$6` is the note, `$7` the most
-- friends of an account, `$8` the most invites that wait for one and `$9` how long one waits,
-- in seconds. The verdict is the first case that holds, in the order of the branches below.
--
-- One invite id is taken for every invite judged, stored or not, so the ids tell nobody
-- whether an address was found. `other_names` are the names of the invited account's
-- characters when the invite is stored. No row means the login has moved on.
--
-- The statement runs after lock_accounts.sql and delete_run_out_account_invites.sql in one
-- transaction.
with held as (
  select 1 as one
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
next_id as materialized (
  select nextval(pg_get_serial_sequence('account_friend_invite', 'invite_id'))
    as invite_id
  from held
),
judged as (
  select case
    when (select count(*) from account_friendship where account_id = $2) >= $7
      then 'own_friends_full'
    when not exists (select 1 from account where account_id = $4)
      then 'nobody_found'
    when $4 = $2
      then 'own_account'
    when exists (
      select 1 from account_friendship
      where account_id = $2 and friend_account_id = $4
    )
      then 'already_friends'
    when $5::boolean
      then 'character_blocks'
    when exists (
      select 1 from account_social where account_id = $4 and ignores_strangers
    ) and not exists (
      select 1
      from character_friendship as entry
      join character as lister on lister.character_id = entry.character_id
      join character as listed on listed.character_id = entry.other_character_id
      where lister.account_id = $4
        and listed.account_id = $2
        and entry.friendship_type in (0, 4)
    )
      then 'refuses_strangers'
    when (
      select count(*) from account_friend_invite
      where invitee_account_id = $4 and expires_at > now()
    ) >= $8
      then 'invites_full'
    when exists (
      select 1 from account_friend_invite
      where (inviter_account_id = $2 and invitee_account_id = $4)
        or (inviter_account_id = $4 and invitee_account_id = $2)
    )
      then 'invite_waits'
    when exists (
      select 1
      from character_friendship as entry
      join character as lister on lister.character_id = entry.character_id
      join character as listed on listed.character_id = entry.other_character_id
      where lister.account_id = $4
        and listed.account_id = $2
        and entry.friendship_type = 1
    )
      then 'ignored'
    else 'stored'
  end as verdict
  from held
),
stored as (
  insert into account_friend_invite (
    invite_id, inviter_account_id, invitee_account_id, note, expires_at
  )
  select next_id.invite_id, $2, $4, $6, now() + $9::int * interval '1 second'
  from judged, next_id
  where judged.verdict = 'stored'
)
select
  judged.verdict,
  array(
    select name from character
    where account_id = $4 and judged.verdict = 'stored'
    order by character_id
  ) as other_names
from judged, next_id;
