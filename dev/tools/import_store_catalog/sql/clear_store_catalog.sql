-- Removes every row the import wrote. One statement, so an offer and its tile go together.
with offers as (
  delete from store_offer where source = 'reported_retail_record'
), tiles as (
  delete from store_group where source = 'reported_retail_record'
)
delete from store_category where source = 'reported_retail_record'
