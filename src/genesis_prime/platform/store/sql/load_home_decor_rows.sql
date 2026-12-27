-- The placed ones among the decor ids $2 of the residence $1, as load_home_decor.sql gives them:
-- an id that is in the crate, destroyed or of another residence gives no row.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id, d.decor_type, d.mannequin_word,
  d.plot_index, d.scale, d.position_x, d.position_y, d.position_z, d.rotation_x, d.rotation_y,
  d.rotation_z, d.rotation_w, coalesce(d.parent_decor_id, 0) as parent_decor_id
from residence_decor d
where d.residence_id = $1 and d.decor_id = any($2) and d.decor_type <> 0
order by d.decor_id;
