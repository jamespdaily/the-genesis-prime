-- The account's entitlements (0x968, 0x973): one row for each Entitlement id an account has a
-- count of from what it took. The counts the server gives every account are not stored.
create table account.account_entitlement (
  account_id bigint not null,
  entitlement_id integer not null,
  entitlement_count integer not null,
  constraint account_entitlement_pkey primary key (account_id, entitlement_id),
  constraint account_entitlement_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_entitlement_id_is_positive check (entitlement_id > 0),
  constraint account_entitlement_count_is_positive check (entitlement_count > 0)
);

comment on table account.account_entitlement is
  'The entitlements each account has gained, beyond what every account is given.';
comment on column account.account_entitlement.entitlement_id is
  'The entitlement.';
comment on column account.account_entitlement.entitlement_count is
  'How many of it the account has gained.';
