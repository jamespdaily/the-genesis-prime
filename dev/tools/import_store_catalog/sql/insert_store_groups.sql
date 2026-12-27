insert into store_group
  (group_id, name, description, display_flags, display_info_id, category_ids, positions, source)
select group_id, name, description, display_flags, display_info_id, category_ids, positions,
  'reported_retail_record'
from jsonb_to_recordset($1) as given(
  group_id integer, name text, description text, display_flags integer,
  display_info_id integer, category_ids integer[], positions integer[])
