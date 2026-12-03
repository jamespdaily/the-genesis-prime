-- The drop lists the import owns: every list of source `retail_record` that no run has
-- retired, with the signature of its rows and whether it is a rank guess (each item and its drops, in item order, as
-- `item:drops` joined by commas), so the import can tell a list it would write again from
-- one it would change. Lists of any other source are not returned.
select
  l.id,
  l.creature_id,
  l.page_url,
  l.captured,
  coalesce(l.version, '') as version,
  l.kills,
  l.rank_guess,
  coalesce((
    select string_agg(d.item2_id::text || ':' || d.drops::text, ',' order by d.item2_id)
    from creature_drop as d
    where d.list_id = l.id
  ), '') as rows_signature
from creature_drop_list as l
where l.source = 'retail_record' and l.retired_by_import is null
order by l.creature_id;
