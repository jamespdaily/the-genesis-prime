-- The account friends of the account `$1`, one row each, friendship ids ascending. The name is
-- the friend's display name, else the name of their character saved last, else 'Account Friend'
-- for an account with neither. `private_note` is the note the account `$1` wrote on the friend.
-- `last_played_unix_ms` is when a character of theirs was last saved, in Unix milliseconds, and
-- null for an account with no character.
select
  friendship.friendship_id,
  friendship.friend_account_id,
  coalesce(social.display_name, latest.name, 'Account Friend') as name,
  coalesce(social.public_note, '') as public_note,
  friendship.private_note,
  (extract(epoch from latest.last_saved_at) * 1000)::bigint as "last_played_unix_ms?"
from account_friendship as friendship
left join account_social as social
  on social.account_id = friendship.friend_account_id
left join lateral (
  select character.name, character.last_saved_at
  from character
  where character.account_id = friendship.friend_account_id
  order by character.last_saved_at desc, character.character_id desc
  limit 1
) as latest on true
where friendship.account_id = $1
order by friendship.friendship_id;
