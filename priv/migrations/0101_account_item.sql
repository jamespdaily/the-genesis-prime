-- The account inventory (0x96D, 0x975, 0x97C, opcode.0x839): one row for each entry an account
-- holds, the AccountItem row it is. The row id is the entry id the client's take names. An
-- account may hold one AccountItem row several times, each its own entry.
create table account.account_item (
  account_item_row_id bigint generated always as identity,
  account_id bigint not null,
  account_item_id integer not null,
  constraint account_item_pkey primary key (account_item_row_id),
  constraint account_item_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_item_is_positive
    check (account_item_id > 0)
);

comment on table account.account_item is
  'The account inventory: one row for each entry an account holds.';
comment on column account.account_item.account_item_row_id is
  'The entry''s id, by which a take names it.';
comment on column account.account_item.account_item_id is
  'The account item the entry is.';

-- The entries a list reads, in entry id order.
create index account_item_account_idx
  on account.account_item (account_id, account_item_row_id);

-- The daily login rewards an account was keeping become entries of its inventory, in the order
-- of their login days.
insert into account.account_item (account_id, account_item_id)
  select held.account_id, held.account_item_id
  from account.account_daily_login_held as held
  order by held.account_id, held.login_day;

drop table account.account_daily_login_held;
