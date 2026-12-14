-- The daily login an account holds: the login days counted, the streak, the UTC day number of the
-- last day counted and the last login day claimed. An account with no row has none.
select
  login_days,
  streak,
  last_login_day,
  claimed_through
from account_daily_login
where account_id = $1;
