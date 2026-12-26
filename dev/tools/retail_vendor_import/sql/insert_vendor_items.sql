-- Writes the items the import wants as retail-record rows, one for each position of the lists
-- `$1` to `$3`: the vendor's creature, the item's place in the window and the item. A place or
-- item another source holds is refused by the table's keys.
insert into vendor_item (creature_id, position, item_id, source)
select creature_id, position, item_id, 'retail_record'
from unnest($1::int[], $2::int[], $3::int[])
  as incoming (creature_id, position, item_id);
