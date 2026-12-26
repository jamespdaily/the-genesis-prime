-- How many rows of each vendor table the vendor import owns: the vendors of source
-- retail_record or client and the items of source retail_record.
select
  (select count(*)::int from vendor where source in ('retail_record', 'client')) as vendors,
  (select count(*)::int from vendor_item where source = 'retail_record') as items;
