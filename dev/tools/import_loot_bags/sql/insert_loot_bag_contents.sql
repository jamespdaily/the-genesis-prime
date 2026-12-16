-- Writes the contents the import wants as retail-record rows, one for each position of the
-- lists `$1` to `$6`: the bag's Item2, the item it gave, the recorded openings (kills), how many
-- gave the item (drops), the page's address and its capture stamp. A bag that another source
-- holds an item of is refused by the table's primary key.
insert into loot_bag_content (bag_item2_id, item2_id, kills, drops, page_url, captured, source)
select bag_item2_id, item2_id, kills, drops, page_url, captured, 'retail_record'
from unnest($1::int[], $2::int[], $3::int[], $4::int[], $5::text[], $6::text[])
  as incoming (bag_item2_id, item2_id, kills, drops, page_url, captured);
