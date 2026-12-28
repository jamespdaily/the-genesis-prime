-- The items a guild's bank holds, one row for each stack in a slot of a tab.

create table "character".guild_bank_item (
  item_guid bigint not null,
  guild_id bigint not null,
  tab smallint not null,
  slot smallint not null,
  item2_id integer not null,
  stack_count integer not null,
  random_stats bigint not null,
  charges integer not null,
  item_flags smallint not null,
  durability_lost smallint not null,
  constraint guild_bank_item_pkey primary key (item_guid),
  -- No cascade: a guild is deleted only after every item has left its bank.
  constraint guild_bank_item_tab foreign key (guild_id, tab)
    references "character".guild_bank_tab (guild_id, tab),
  -- Checked at the end of a statement, so one update swaps two items.
  constraint guild_bank_item_one_in_a_slot unique (guild_id, tab, slot)
    deferrable initially immediate,
  constraint guild_bank_item_slot_is_real check (slot between 0 and 127),
  constraint guild_bank_item_counts check (stack_count > 0 and durability_lost >= 0),
  constraint guild_bank_item_item2_id_fits_the_message check (item2_id between 1 and 262143),
  -- The word of migration 0025: 0, or version 1 with the unused bytes empty and a roll.
  constraint guild_bank_item_random_stats_version check (
    random_stats = 0
    or (
      random_stats >> 56 = 1
      and random_stats & x'00ffff0000000000'::bigint = 0
      and random_stats & x'000000ffffffffff'::bigint <> 0
    )
  ),
  constraint guild_bank_item_charges_are_not_negative check (charges >= 0),
  constraint guild_bank_item_flags_are_the_known_bits
    check (item_flags >= 0 and (item_flags & ~9) = 0)
);

comment on table "character".guild_bank_item is 'Each stack of items in a guild''s bank.';
comment on column "character".guild_bank_item.item_guid is 'The item, under the guid it keeps wherever it goes.';
comment on column "character".guild_bank_item.guild_id is 'The guild.';
comment on column "character".guild_bank_item.tab is 'The tab, counted from 0.';
comment on column "character".guild_bank_item.slot is 'The slot of the tab, counted from 0.';
comment on column "character".guild_bank_item.item2_id is 'The item, an Item2 id.';
comment on column "character".guild_bank_item.stack_count is 'How many the stack holds.';
comment on column "character".guild_bank_item.random_stats is 'The item''s random-stat word.';
comment on column "character".guild_bank_item.charges is 'The charges the item has left.';
comment on column "character".guild_bank_item.item_flags is 'The item''s flags byte.';
comment on column "character".guild_bank_item.durability_lost is 'The points of durability the item has lost.';
