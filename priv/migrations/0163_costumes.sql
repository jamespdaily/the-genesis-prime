-- The looks an account has unlocked from items, the costumes each character saves from them and
-- the one it wears.

create table account.account_costume_item (
  account_id bigint not null,
  item2_id integer not null,
  constraint account_costume_item_pkey primary key (account_id, item2_id),
  constraint account_costume_item_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_costume_item_item_is_positive
    check (item2_id > 0)
);

comment on table account.account_costume_item is 'The looks an account has unlocked, one row for each item.';
comment on column account.account_costume_item.account_id is 'The account that unlocked the look; every character of it may use it.';
comment on column account.account_costume_item.item2_id is 'The client''s Item2 row whose look it is.';

create table "character".character_costume (
  character_id bigint not null,
  costume_index smallint not null,
  shown_slots bigint not null,
  item2_ids integer[] not null,
  dyes bigint[] not null,
  constraint character_costume_pkey primary key (character_id, costume_index),
  constraint character_costume_character_exists
    foreign key (character_id) references "character".character (character_id) on delete cascade,
  constraint character_costume_index_is_0_to_11
    check (costume_index between 0 and 11),
  constraint character_costume_shown_slots_fit_32_bits
    check (shown_slots between 0 and 4294967295),
  constraint character_costume_has_seven_items
    check (cardinality(item2_ids) = 7),
  constraint character_costume_has_seven_dyes
    check (cardinality(dyes) = 7)
);

comment on table "character".character_costume is 'The costumes a character has saved, one row for each index saved.';
comment on column "character".character_costume.character_id is 'The character whose costume it is.';
comment on column "character".character_costume.costume_index is 'Which of the client''s 12 costumes, counted from 0.';
comment on column "character".character_costume.shown_slots is 'The slots the costume shows: bit 0 chest, 1 legs, 2 head, 3 shoulder, 4 feet, 5 hands, 6 weapon.';
comment on column "character".character_costume.item2_ids is 'The Item2 row of each of the seven pieces, in the order of the bits of shown_slots, 0 for none.';
comment on column "character".character_costume.dyes is 'The dye of each of the seven pieces, in the same order; all 0, since no dye can be used yet.';

alter table "character".character
  add column costume_index smallint,
  add constraint character_costume_index_worn_is_0_to_11
    check (costume_index between 0 and 11);

comment on column "character".character.costume_index is 'The index of the costume the character wears, empty when it wears none.';
