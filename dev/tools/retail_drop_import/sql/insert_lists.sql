-- Writes the lists the import wants (`$1` is the run that writes them; `$2` to the last
-- parameter are the columns of the lists: creature, page address, capture stamp, version
-- with an empty text for a list that names none, and kills) as retail-record lists. A
-- creature that another list holds, one no run has retired, is refused by the table's
-- unique index on the creature.
insert into creature_drop_list (creature_id, kills, page_url, captured, version, source, import_id)
select creature_id, kills, page_url, captured, nullif(version, ''), 'retail_record', $1
from unnest($2::int[], $3::text[], $4::text[], $5::text[], $6::int[])
  as incoming (creature_id, page_url, captured, version, kills);
