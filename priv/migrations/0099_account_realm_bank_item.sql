-- The realm bank: the items the characters of one account share. An item is in one table, its
-- character's (`character.character_item`) or this one, and keeps its guid when it moves.
-- The client's realm bank holds bag indexes 0 to 249, and an item in it keeps no refund.
--
-- One statement of the store names items of both tables (a swap, a merge), and each is written
-- against `character_item`. So the store's transaction first moves the account's realm bank
-- into the character's rows at location 10, runs the statement, and moves every row at
-- location 10 back here. The constraint trigger below refuses to commit a row left there, so
-- location 10 is only ever seen inside that transaction.
create table account.realm_bank_item (
  item_guid bigint not null,
  account_id bigint not null,
  item2_id integer not null,
  bag_index integer not null,
  stack_count integer not null,
  random_stats bigint not null default 0,
  charges integer,
  item_flags smallint not null default 0,
  expires_at_unix_ms bigint,
  constraint realm_bank_item_pkey primary key (item_guid),
  constraint realm_bank_item_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint realm_bank_item_item2_id_fits_the_message
    check (item2_id between 1 and 262143),
  constraint realm_bank_item_bag_index_is_a_slot_of_the_realm_bank
    check (bag_index >= 0 and bag_index < 250),
  constraint realm_bank_item_stack_count_is_positive check (stack_count >= 1),
  -- The word of migration 0025: 0, or version 1 with the unused bytes empty and a roll.
  constraint realm_bank_item_random_stats_version check (
    random_stats = 0
    or (
      random_stats >> 56 = 1
      and random_stats & x'00ffff0000000000'::bigint = 0
      and random_stats & x'000000ffffffffff'::bigint <> 0
    )
  ),
  constraint realm_bank_item_charges_are_not_negative check (charges >= 0),
  constraint realm_bank_item_flags_are_the_known_bits
    check (item_flags >= 0 and (item_flags & ~9) = 0),
  constraint realm_bank_item_expiry_is_a_moment check (expires_at_unix_ms >= 0),
  -- Deferrable for the same reason as character_item_one_per_slot: a swap is one update.
  constraint realm_bank_item_one_per_slot
    unique (account_id, bag_index) deferrable initially immediate
);

comment on table account.realm_bank_item is
  'Each item stack in an account''s shared realm bank.';
comment on column account.realm_bank_item.item_guid is
  'The item''s guid, the same it had in a character''s bags.';
comment on column account.realm_bank_item.bag_index is
  'The slot of the realm bank the stack is in.';

alter table "character".character_item
  drop constraint character_item_location_is_held_by_the_client,
  add constraint character_item_location_is_held_by_the_client
    check (location in (0, 1, 2, 10)),
  drop constraint character_item_bag_index_is_a_slot_of_its_location,
  add constraint character_item_bag_index_is_a_slot_of_its_location
    check (bag_index >= 0 and bag_index < case location
      when 0 then 31
      when 1 then 96
      when 10 then 250
      else 232
    end);

create function "character".refuse_a_committed_realm_bank_row() returns trigger
language plpgsql as $$
begin
  if exists (
    select 1 from "character".character_item
    where item_guid = new.item_guid and location = 10
  ) then
    raise check_violation using
      constraint = 'character_item_realm_bank_row_is_returned',
      message = 'a realm bank item was left in a character''s items';
  end if;
  return null;
end
$$;
comment on function "character".refuse_a_committed_realm_bank_row() is
  'Refuses to commit a realm bank item that is still among a character''s items.';
create constraint trigger character_item_realm_bank_row_is_returned
  after insert or update on "character".character_item
  deferrable initially deferred
  for each row when (new.location = 10)
  execute function "character".refuse_a_committed_realm_bank_row();
