-- The creatures that hold an auto-attack row no run has retired of a source other than
-- `retail_record` and `retail_page_by_name`: the world database, the server's own choice or
-- a game master. A creature planned by name leaves these rows alone. The retail-record rows
-- are not here: the same run retires those of a creature that no stored spawn places, so a
-- creature planned by name holds none after it.
select distinct creature_id
from creature_auto_attack
where retired_by_import is null
  and source not in ('retail_record', 'retail_page_by_name')
order by creature_id;
