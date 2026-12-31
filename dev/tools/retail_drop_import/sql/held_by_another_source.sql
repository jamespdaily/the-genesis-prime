-- The creatures that hold an active list of a source other than `retail_record`. The import
-- neither writes nor retires such a list, and the table holds one active list for each
-- creature, so it writes none of its own for them.
select creature_id
from creature_drop_list
where source <> 'retail_record' and retired_by_import is null
order by creature_id;
