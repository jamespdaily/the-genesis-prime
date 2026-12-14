-- What an account holds of its daily login window (0x96E, 0x78F, opcode.0x96e,
-- opcode.0x78f), shared by every character of the account: the login days counted, the days in
-- a row up to the last one counted, the last UTC day counted and the last login day whose
-- reward was claimed. A day is a UTC day, counted as its number since 1970-01-01, and the
-- first entry of a day counts it once for the account. An account that never entered has no
-- row, which reads as all zeros.
create table account_daily_login (
  account_id bigint not null,
  login_days integer not null,
  streak integer not null,
  last_login_day integer not null,
  claimed_through integer not null,
  constraint account_daily_login_pkey primary key (account_id),
  constraint account_daily_login_account_exists
    foreign key (account_id) references account (account_id) on delete cascade,
  constraint account_daily_login_days_are_not_negative
    check (login_days >= 0 and streak >= 0 and last_login_day >= 0 and claimed_through >= 0),
  constraint account_daily_login_claims_only_counted_days
    check (claimed_through <= login_days)
);

comment on table account_daily_login is
  'The daily login an account holds: the days counted, the streak, the last UTC day counted and the last day claimed; no row reads as all zeros.';
comment on column account_daily_login.login_days is
  'The login days counted for the account, each UTC day with a first entry counting once.';
comment on column account_daily_login.streak is
  'The consecutive UTC days, up to and including last_login_day, on which the account entered.';
comment on column account_daily_login.last_login_day is
  'The UTC day number (days since 1970-01-01) of the last day counted.';
comment on column account_daily_login.claimed_through is
  'The last login day whose reward was claimed: a claim takes the days after it, up to login_days.';

-- The login days whose reward stays in the account inventory (a milestone day, flags with the
-- multi-redeem bit, or a day whose bags were full): one row for each day and the AccountItem the
-- day's DailyLoginReward row names. The account inventory's list and take are not built, so a
-- row stays until they are.
create table account_daily_login_held (
  account_id bigint not null,
  login_day integer not null,
  account_item_id integer not null,
  constraint account_daily_login_held_pkey primary key (account_id, login_day),
  constraint account_daily_login_held_account_exists
    foreign key (account_id) references account (account_id) on delete cascade,
  constraint account_daily_login_held_day_is_positive
    check (login_day > 0 and account_item_id > 0)
);

comment on table account_daily_login_held is
  'The daily login rewards an account keeps in its account inventory: one row for each login day and the account item it gives.';
comment on column account_daily_login_held.login_day is
  'The login day of the reward, counted from 1.';
comment on column account_daily_login_held.account_item_id is
  'The account item the day''s reward gives.';
