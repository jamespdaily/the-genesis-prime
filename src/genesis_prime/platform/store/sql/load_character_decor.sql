-- The decor of one character's residence as the load hands it to world entry, in the crate and
-- placed: none when the character holds no residence or no decor. A decor with no parent gives
-- 0, which is no decor's id.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id, d.decor_type, d.mannequin_word,
  d.plot_index, d.scale, d.position_x, d.position_y, d.position_z, d.rotation_x, d.rotation_y,
  d.rotation_z, d.rotation_w, coalesce(d.parent_decor_id, 0) as parent_decor_id
from residence_decor d
join residence r on r.residence_id = d.residence_id
where r.character_id = $1
order by d.decor_id;
