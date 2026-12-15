-- The unlock entries an account holds (0x981 lists them at a world entry, 0x982 adds one;
-- opcode.0x981, opcode.0x982), shared by every character of the account: one row for each
-- GenericUnlockEntry the account has unlocked, such as the entry a dye item gives. The id is the
-- client's table row, which must exist in GenericUnlockEntry; the server's tables decide that
-- when an entry is given, not this table. An account that unlocked nothing has no row.
create table account_generic_unlock (
  account_id bigint not null,
  generic_unlock_entry_id integer not null,
  constraint account_generic_unlock_pkey primary key (account_id, generic_unlock_entry_id),
  constraint account_generic_unlock_account_exists
    foreign key (account_id) references account (account_id) on delete cascade,
  constraint account_generic_unlock_entry_is_positive
    check (generic_unlock_entry_id > 0)
);

comment on table account_generic_unlock is
  'The unlock entries an account holds, one row for each; the list the client is sent at a world entry is these rows in entry id order.';
comment on column account_generic_unlock.generic_unlock_entry_id is
  'The GenericUnlockEntry row, as the client''s table numbers it, from 1.';
