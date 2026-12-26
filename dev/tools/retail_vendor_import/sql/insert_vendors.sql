-- Writes a vendor for each position of the lists `$1` and `$2`: the creature and the source of
-- its row. A creature another source already holds keeps that row. The multipliers are the
-- table's defaults.
insert into vendor (creature_id, source)
select creature_id, source
from unnest($1::int[], $2::text[]) as incoming (creature_id, source)
on conflict (creature_id) do nothing;
