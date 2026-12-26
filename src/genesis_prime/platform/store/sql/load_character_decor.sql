-- The decor of one character's residence as the load hands it to world entry: none when the
-- character holds no residence or no decor.
select d.decor_id, d.housing_decor_info_id, d.color_shift_id
from residence_decor d
join residence r on r.residence_id = d.residence_id
where r.character_id = $1
order by d.decor_id;
