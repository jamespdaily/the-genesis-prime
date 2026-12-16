-- Every row of the loot bags' contents, in bag and item order: the bag's Item2, an item it gave
-- and how many recorded openings gave it.
select
  bag_item2_id,
  item2_id,
  drops
from loot_bag_content
order by bag_item2_id, item2_id;
