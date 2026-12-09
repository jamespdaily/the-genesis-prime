-- Gives the character with this id ($1), of the account with this login name ($3),
-- the faction $2 and changes nothing else of it: its class, level, saved experience,
-- saved health, items and action sets stay as they are. Only a character of that
-- account is changed: no character of that id of that account gives no row.
update character
set faction_id = $2
where character_id = $1
  and account_id in (select account_id from account where login_name = $3)
returning character_id;
