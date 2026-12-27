-- The account an account friend invite names, one of three ways: by the login name `$1`
-- without regard to case (account_login_name_folded), by the character of the folded name `$2`
-- (as find_character_by_name.sql folds it), or by the character id `$3`. An unused way is
-- empty or 0. `blocks` says whether the character named by name refuses friend requests: the
-- other ways do not judge it. No row means nobody is named.
select found.account_id, found.blocks
from (
  select account.account_id, false as blocks
  from account
  where $1::text <> '' and lower(account.login_name) = lower($1::text)
  union all
  select character.account_id, character.friend_requests_blocked
  from character
  where $2::text <> '' and lower(character.name collate "und-x-icu") = $2::text
  union all
  select character.account_id, false
  from character
  where character.character_id = $3
) as found
limit 1;
