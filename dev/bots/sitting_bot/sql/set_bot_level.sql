-- Makes the character with this id ($1), of the account with this login name ($3), a
-- character of level $2 and changes nothing else of it but its saved experience and
-- saved health: it holds no saved experience, so it enters with the least experience of
-- the level, and no saved health, so it enters at full health. Its faction, class,
-- items and action sets stay as they are. Only a character of that account is
-- changed: no character of that id of that account gives no row.
update character
set
  level = $2,
  experience = null,
  health = null
where character_id = $1
  and account_id in (select account_id from account where login_name = $3)
returning character_id;
