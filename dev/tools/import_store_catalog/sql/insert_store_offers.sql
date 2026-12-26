insert into store_offer
  (offer_id, group_id, name, description, display_flags,
   omnibits, omnibits_list, omnibits_off, protobucks, protobucks_list, protobucks_off,
   account_item_ids, counts, source)
select offer_id, group_id, name, description, display_flags,
  omnibits, omnibits_list, omnibits_off, protobucks, protobucks_list, protobucks_off,
  account_item_ids, counts, 'reported_retail_record'
from jsonb_to_recordset($1) as given(
  offer_id integer, group_id integer, name text, description text, display_flags integer,
  omnibits integer, omnibits_list integer, omnibits_off real,
  protobucks integer, protobucks_list integer, protobucks_off real,
  account_item_ids integer[], counts integer[])
