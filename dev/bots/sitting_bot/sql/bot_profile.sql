-- The race, class, faction and level of the character with this id ($1), of the account with
-- this login name ($2): the facts the client's own equip answers depend on. No character of
-- that id of that account gives no row.
select race_id, class_id, faction_id, level
from character
where character_id = $1
  and account_id in (select account_id from account where login_name = $2);
