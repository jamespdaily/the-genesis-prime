-- Moves the item `$5` out of the mail `$4` into the bags of the character `$1` of the account `$2`,
-- at the bag index `$6`, under its guid and with the words it had in the mail, and marks the mail
-- read, keeping the moment of one that is read already, and not returnable. It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only when the mail is the character's,
-- is due, has not run out, asks nothing for its goods (or has no sender to ask it) and holds the
-- item; otherwise it changes nothing and returns no row. A slot that holds an
-- item breaks `character_item_one_per_slot`, and the statement changes nothing.
--
-- The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction.
with mail as (
  select character_mail.mail_id, character.character_id
  from character_mail
  join character on character.character_id = character_mail.recipient_id
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character_mail.mail_id = $4
    and character_mail.deliver_at <= now()
    and (character_mail.expires_at is null or character_mail.expires_at > now())
    and (character_mail.cod_credits = 0 or character_mail.sender_id is null)
),
taken as (
  delete from mail_item as item
  using mail
  where item.mail_id = mail.mail_id
    and item.item_guid = $5
  returning mail.mail_id, mail.character_id, item.item_guid, item.item2_id, item.stack_count,
    item.random_stats, item.charges, item.item_flags, item.durability_lost
),
marked as (
  update character_mail
  set returnable = false,
      read_at = coalesce(character_mail.read_at, now())
  from taken
  where character_mail.mail_id = taken.mail_id
  returning character_mail.mail_id
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, durability_lost)
overriding system value
select item_guid, character_id, item2_id, 1, $6, stack_count, random_stats, charges, item_flags, durability_lost
from taken
returning item_guid;
