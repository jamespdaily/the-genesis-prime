-- Stores the account's counted login day `$6` (a UTC day number) of the character `$1` of the
-- account `$2`, when the login that counts it still holds the character (its `session_epoch`
-- `$3` is the stored one): the days counted `$4` and the streak `$5` after it. The row is made
-- when the account has none, with nothing claimed. A row that already holds that day or a later
-- one is left as it is, so two characters that count the same day store it once and no save
-- lowers a count, and `claimed_through` is never touched here. It returns one row when it made
-- or raised the row and none otherwise.
insert into account_daily_login (account_id, login_days, streak, last_login_day, claimed_through)
select character.account_id, $4, $5, $6, 0
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
on conflict (account_id) do update
  set login_days = excluded.login_days,
      streak = excluded.streak,
      last_login_day = excluded.last_login_day
  where account_daily_login.last_login_day < excluded.last_login_day
returning login_days;
