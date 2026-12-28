-- The account friend invites that wait for the account `$1` and are not past their end, invite
-- ids ascending. The inviter's name is chosen as load_account_friends.sql chooses a friend's.
-- `milliseconds_left` is the time until the invite ends.
select
  invite.invite_id,
  invite.inviter_account_id,
  coalesce(social.display_name, latest.name, 'Account Friend') as name,
  invite.note,
  invite.seen,
  (extract(epoch from invite.expires_at - now()) * 1000)::bigint as milliseconds_left
from account_friend_invite as invite
left join account_social as social
  on social.account_id = invite.inviter_account_id
left join lateral (
  select character.name
  from character
  where character.account_id = invite.inviter_account_id
  order by character.last_saved_at desc, character.character_id desc
  limit 1
) as latest on true
where invite.invitee_account_id = $1 and invite.expires_at > now()
order by invite.invite_id;
