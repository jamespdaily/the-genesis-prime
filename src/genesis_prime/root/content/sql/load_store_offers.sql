select offer_id, group_id, name, description, display_flags,
  omnibits, omnibits_list, omnibits_off,
  protobucks, protobucks_list, protobucks_off,
  account_item_ids, counts
from store_offer
order by offer_id
