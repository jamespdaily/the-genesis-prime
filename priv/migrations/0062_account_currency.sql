-- What an account holds of each account currency (the client's AccountCurrencyType rows), shared
-- by every character of the account. A currency with no row is held at 0. The client's table
-- has no cap column, so the server sets none; the column is 64-bit. Which ids exist is the
-- client's AccountCurrencyType table, which the turn-in reads.

create table account_currency (
  account_id bigint not null,
  account_currency_type_id smallint not null,
  amount bigint not null,
  constraint account_currency_pkey primary key (account_id, account_currency_type_id),
  constraint account_currency_account_exists
    foreign key (account_id) references account (account_id) on delete cascade,
  constraint account_currency_type_is_positive
    check (account_currency_type_id > 0),
  constraint account_currency_amount_is_not_negative
    check (amount >= 0)
);

comment on table account_currency is
  'The amount an account holds of each account currency it has earned; a currency with no row is held at 0.';
comment on column account_currency.account_currency_type_id is
  'The client''s AccountCurrencyType id.';
comment on column account_currency.amount is
  'The account''s total of that currency, shared by all its characters; the server sets no cap.';
