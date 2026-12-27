-- The residence of one character as the load hands it to world entry: no row when the character
-- holds none, the one row otherwise (a character holds at most one residence). The house plot's
-- stored plug comes with it (index 0 of residence_plug, by its primary key), 0 for no row, and
-- who may enter the home.
select
  residence.residence_id,
  residence.housing_property_info_id,
  coalesce(residence_plug.housing_plug_item_id, 0)::int as house_plug_item_id,
  residence.privacy::int as privacy
from residence
left join residence_plug
  on residence_plug.residence_id = residence.residence_id
  and residence_plug.plot_index = 0
where residence.character_id = $1;
