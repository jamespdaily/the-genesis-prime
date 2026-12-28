-- The items of the mail list_due_mail.sql lists for the character `$1` and the list `$2`, by the
-- mail's id and then by position. It changes nothing and takes no lock. A mail that came since that list has
-- items here that no listed mail holds; the caller leaves them out. The columns after the item's
-- own are its crafted_item row, all NULL for an item no one crafted, then its item_runes row,
-- NULL for an item whose runes and slots never changed.
select
  item.mail_id,
  item.item_guid,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from mail_item as item
join character_mail as mail on mail.mail_id = item.mail_id
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where mail.recipient_id = $1
  and mail.deliver_at <= now()
  and (mail.expires_at is null or mail.expires_at > now())
  and not (mail.mail_id = any($2::bigint[]))
order by item.mail_id, item.position;
