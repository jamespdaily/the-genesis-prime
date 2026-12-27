insert into store_category
  (category_id, parent_id, position, visible, name, description, source)
select category_id, parent_id, position, visible, name, description,
  'reported_retail_record'
from jsonb_to_recordset($1) as given(
  category_id integer, parent_id integer, position integer, visible boolean,
  name text, description text)
