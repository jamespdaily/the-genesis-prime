-- The account's characters as the character list needs them, in the order they
-- were created, each with the Item2 ids of the items it holds at location 0
-- (worn), in bag order, and the costume it wears (`worn_costume_index`, -1 for a character that
-- wears none or whose worn index holds no saved costume).
select
  character.character_id,
  name,
  gender::int as gender,
  race_id::int as race_id,
  class_id::int as class_id,
  faction_id,
  level,
  path::int as path,
  world_id,
  world_zone_id,
  position_x,
  position_y,
  position_z,
  rotation_yaw,
  rotation_pitch,
  rotation_roll,
  look_labels,
  look_values,
  bones,
  needs_rename,
  shown_title_id,
  input_key_set,
  array(
    select item2_id
    from character_item
    where character_item.character_id = character.character_id
      and location = 0
    order by bag_index
  ) as worn_item2_ids,
  coalesce(worn.costume_index::int, -1) as worn_costume_index,
  coalesce(worn.shown_slots, 0) as worn_shown_slots,
  coalesce(worn.item2_ids, '{}') as worn_costume_item2_ids,
  coalesce(worn.dyes, '{}') as worn_costume_dyes
from character
left join character_costume as worn
  on worn.character_id = character.character_id
  and worn.costume_index = character.costume_index
where account_id = $1
order by character.character_id;
