-- The purchases of the item store, one row each, which the store window's History lists. A row
-- copies the offer's name and price, so a later import of the offers does not rewrite what an
-- account bought.

create table account.account_purchase (
  purchase_id bigint generated always as identity,
  account_id bigint not null,
  offer_id integer not null,
  offer_name text not null,
  account_currency_type_id smallint not null,
  price bigint not null,
  purchased_at timestamptz not null default now(),
  constraint account_purchase_pkey primary key (purchase_id),
  constraint account_purchase_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_purchase_price_is_positive check (price > 0)
);
create index account_purchase_by_account
  on account.account_purchase (account_id, purchase_id desc);
comment on table account.account_purchase is 'One purchase an account made in the item store.';
comment on column account.account_purchase.purchase_id is 'The number the client names the purchase by; a later purchase has a higher one.';
comment on column account.account_purchase.account_id is 'The account that bought.';
comment on column account.account_purchase.offer_id is 'The number of the offer as it was when bought.';
comment on column account.account_purchase.offer_name is 'The offer''s name as it was when bought.';
comment on column account.account_purchase.account_currency_type_id is 'The client''s AccountCurrencyType id it was paid in.';
comment on column account.account_purchase.price is 'What was paid, in that currency.';
comment on column account.account_purchase.purchased_at is 'When it was bought.';
