-- Moves items of the character `$1` into the mail `$2`: each item of the lists `$3` to `$7` at the
-- same position (its guid, bag index, Item2, count and flags byte) that is still in the bags as
-- named and has no moment it runs out leaves the character's rows and becomes a row of the mail
-- under its guid, with its own random-stat word and charges, at the list's position counted from 0.
-- A refund is not kept. Bit 3 of the flags is not compared: the end of a refund sets it in
-- memory alone (item_refund `closed_at`), and the row moves with the flags it has. It returns the
-- guid of each item moved: fewer than were named means one was not as the request holds it, and the
-- transaction is then rolled back.
--
-- It runs after send_mail.sql in the send's transaction, under the character's row lock, which
-- every write of its items takes.
with named as (
  select item.item_guid, item.bag_index, item.item2_id, item.stack_count, item.item_flags,
    (item.ordinality - 1)::smallint as position
  from unnest($3::bigint[], $4::int[], $5::int[], $6::int[], $7::int[])
    with ordinality as item (item_guid, bag_index, item2_id, stack_count, item_flags, ordinality)
),
left_bags as (
  delete from character_item as held
  using named
  where held.item_guid = named.item_guid
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = named.bag_index
    and held.item2_id = named.item2_id
    and held.stack_count = named.stack_count
    and (held.item_flags | 8) = (named.item_flags | 8)
    and held.expires_at_unix_ms is null
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost, named.position
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost)
select item_guid, $2, position, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
from left_bags
returning item_guid;
