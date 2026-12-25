-- Mail that carries credits and items. An item is in one table, its character's
-- (`character.character_item`) or this file's `mail_item`, and keeps its guid when it moves, as
-- an item of the realm bank does (migration 0099).
--
-- One order of row locks holds for every transaction that touches mail: the acting character's
-- row, then the mail rows by ascending id, then the items and the purse. The other character of
-- a mail is named by a foreign key alone, so no transaction holds the rows of both.

-- A mail outlives its recipient as it outlives its sender: the recipient's id is emptied when
-- that character is deleted, and the mail then waits for its sender, whose next listing brings it
-- home. A deleted character's mail with no goods is deleted with it (delete_character's own
-- statement), so a mail with no recipient is one whose goods have an owner.
alter table "character".character_mail
  alter column recipient_id drop not null,
  drop constraint character_mail_recipient_exists,
  add constraint character_mail_recipient_exists
    foreign key (recipient_id) references "character"."character" (character_id) on delete set null,
  add column gift_credits bigint not null default 0,
  add column returnable boolean not null default true,
  add column expires_at timestamptz,
  add constraint character_mail_gift_is_not_negative check (gift_credits >= 0);

update "character".character_mail set expires_at = sent_at + interval '30 days';

-- Serves the sender's listing (its mail with no recipient) and the emptying of the sender's id
-- when that character is deleted.
create index character_mail_sender on "character".character_mail (sender_id);

-- The key on the mail has no cascade: a mail that holds an item is not deleted.
create table "character".mail_item (
  item_guid bigint not null,
  mail_id bigint not null,
  position smallint not null,
  item2_id integer not null,
  stack_count integer not null,
  random_stats bigint not null,
  charges integer not null,
  item_flags smallint not null,
  constraint mail_item_pkey primary key (item_guid),
  constraint mail_item_mail_exists
    foreign key (mail_id) references "character".character_mail (mail_id),
  constraint mail_item_one_per_position unique (mail_id, position),
  constraint mail_item_position_is_one_of_ten check (position between 0 and 9),
  constraint mail_item_item2_id_fits_the_message check (item2_id between 1 and 262143),
  constraint mail_item_stack_count_is_positive check (stack_count >= 1),
  -- The word of migration 0025: 0, or version 1 with the unused bytes empty and a roll.
  constraint mail_item_random_stats_version check (
    random_stats = 0
    or (
      random_stats >> 56 = 1
      and random_stats & x'00ffff0000000000'::bigint = 0
      and random_stats & x'000000ffffffffff'::bigint <> 0
    )
  ),
  constraint mail_item_charges_are_not_negative check (charges >= 0),
  constraint mail_item_flags_are_the_known_bits
    check (item_flags >= 0 and (item_flags & ~9) = 0)
);

comment on table "character".character_mail is 'One row for each mail, kept until the recipient deletes it.';
comment on column "character".character_mail.recipient_id is 'The character the mail is for; empty when that character was deleted and the goods wait for the sender.';
comment on column "character".character_mail.gift_credits is 'The credits in the mail; 0 when it holds none or they were taken.';
comment on column "character".character_mail.returnable is 'Whether the recipient may send the mail back; false once anything was taken from it.';
comment on column "character".character_mail.expires_at is 'When the mail runs out; empty for a mail that never does.';
comment on table "character".mail_item is 'Each item stack in a mail.';
comment on column "character".mail_item.item_guid is 'The item''s guid, the same it had in a character''s bags.';
comment on column "character".mail_item.position is 'The order of the item among those of its mail; a taken item leaves a gap.';
