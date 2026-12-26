-- The stacks of the letter `$1`: one of the item `$2` with `$3` charges for each count of the
-- list `$4`, at the list's position counted from 0, each under a new item guid.
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges, item_flags)
select nextval(pg_get_serial_sequence('character_item', 'item_guid')), $1, (stack.position - 1)::smallint, $2, stack.stack_count, 0, $3, 0
from unnest($4::int[]) with ordinality as stack (stack_count, position);
